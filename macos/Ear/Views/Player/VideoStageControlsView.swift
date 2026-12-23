import SwiftUI

/// Floating Liquid Glass bottom seek bar (with sentence ticks), inline volume slider,
/// and Desktop-matched SVG icon controls (`desktop/views/VideoPlayerControls.tsx`).
struct VideoStageControlsView: View {
    @Environment(\.colorScheme) private var colorScheme

    let controller: PlayerController
    @Binding var isScrubbing: Bool
    @Binding var scrubTimeSec: Double
    @Binding var castPopoverPresented: Bool

    @State private var volumeHovered = false

    private static let desktopCycleRates: [PlaybackRate] = [.x0_8, .x1_0, .x1_2, .x1_5, .x2_0]

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let maxTime = max(controller.durationSec, 1)
        let displayedTime = isScrubbing ? scrubTimeSec : controller.currentTimeSec

        VStack(spacing: 8) {
            seekBarWithTicks(displayedTime: displayedTime, maxTime: maxTime, theme: theme)

            HStack(spacing: 6) {
                glassIconButton(
                    icon: controller.isPlaying ? .pause : .play,
                    isActive: false,
                    disabled: controller.mediaMissing,
                    help: L("player.play_pause"),
                    theme: theme
                ) {
                    controller.togglePlay()
                }

                glassIconButton(
                    icon: .repeat,
                    isActive: false,
                    disabled: controller.mediaMissing,
                    help: L("player.repeat_sentence"),
                    theme: theme
                ) {
                    controller.repeatCurrentSentence()
                }

                // Mute button + hover-reveal volume slider
                HStack(spacing: 4) {
                    glassIconButton(
                        icon: controller.isMuted || controller.volume == 0 ? .volumeX : .volume,
                        isActive: controller.isMuted,
                        disabled: false,
                        help: L("player.mute"),
                        theme: theme
                    ) {
                        controller.toggleMute()
                    }

                    if volumeHovered {
                        Slider(
                            value: Binding(
                                get: { controller.isMuted ? 0 : Double(controller.volume) },
                                set: { newVal in
                                    controller.setVolume(Float(newVal))
                                }
                            ),
                            in: 0...1
                        )
                        .controlSize(.mini)
                        .tint(theme.brand)
                        .frame(width: 64)
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
                    }
                }
                .padding(.trailing, volumeHovered ? 4 : 0)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.14)) {
                        volumeHovered = hovering
                    }
                }

                Text("\(CaptionPlayback.formatTime(seconds: displayedTime)) / \(CaptionPlayback.formatTime(seconds: controller.durationSec))")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.86))
                    .padding(.horizontal, 4)

                // Rate capsule: tap cycles Desktop presets (0.8x..2.0x), right-click picks any rate
                Button {
                    cycleDesktopRate()
                } label: {
                    Text(controller.rate.label)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    ForEach(PlaybackRate.allCases) { preset in
                        Button {
                            controller.setRate(preset)
                        } label: {
                            HStack {
                                Text(preset.label)
                                if controller.rate == preset {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                .help("\(L("player.playback_speed")) ([ / ] / 0)")

                Spacer(minLength: 8)

                glassIconButton(
                    icon: .sentencePause,
                    isActive: controller.sentencePause,
                    disabled: controller.sentences.isEmpty,
                    help: L("studio.sentence_pause_hint"),
                    theme: theme
                ) {
                    controller.toggleSentencePause()
                }

                glassIconButton(
                    icon: .repeat,
                    isActive: controller.loopSentence,
                    disabled: controller.sentences.isEmpty,
                    help: L("studio.loop_dojo_hint"),
                    theme: theme
                ) {
                    controller.toggleLoopSentence()
                }

                glassIconButton(
                    icon: controller.maskAll ? .eyeOff : .eye,
                    isActive: controller.maskAll,
                    disabled: controller.sentences.isEmpty,
                    help: L("studio.blind_flow_hint"),
                    theme: theme
                ) {
                    controller.toggleMaskAll()
                }

                if controller.hasSecondaryCaptions {
                    glassIconButton(
                        icon: .languages,
                        isActive: controller.showBilingual,
                        disabled: false,
                        help: L("studio.bilingual"),
                        theme: theme
                    ) {
                        controller.toggleBilingual()
                    }
                }

                if !controller.isAudioOnly {
                    glassIconButton(
                        icon: .subtitleBlock,
                        isActive: controller.blockerEnabled,
                        disabled: controller.mediaMissing,
                        help: "\(L("player.blocker.toggle")) (⇧B)",
                        theme: theme
                    ) {
                        controller.toggleBlocker()
                    }
                }

                // Cast (DLNA + AirPlay)
                Button {
                    castPopoverPresented.toggle()
                } label: {
                    EarIcon(.cast, size: 13)
                        .foregroundStyle(
                            controller.isCastingActive
                                ? Color(red: 0x93 / 255, green: 0xC5 / 255, blue: 0xFD / 255)
                                : .white.opacity(0.92)
                        )
                        .frame(width: 28, height: 28)
                        .background(
                            Circle().fill(
                                controller.isCastingActive
                                    ? theme.brand.opacity(0.35)
                                    : Color.white.opacity(0.14)
                            )
                        )
                        .overlay(
                            Circle().strokeBorder(
                                controller.isCastingActive ? theme.brand : Color.white.opacity(0.22),
                                lineWidth: 1
                            )
                        )
                }
                .buttonStyle(.plain)
                .disabled(controller.mediaMissing || controller.isAudioOnly)
                .help(L("cast.title"))
                .popover(isPresented: $castPopoverPresented, arrowEdge: .top) {
                    CastPopoverView(
                        controller: controller,
                        brandColor: theme.brand,
                        onDismiss: { castPopoverPresented = false }
                    )
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .background(
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func cycleDesktopRate() {
        let rates = Self.desktopCycleRates
        if let idx = rates.firstIndex(of: controller.rate) {
            controller.setRate(rates[(idx + 1) % rates.count])
        } else {
            controller.setRate(.x1_0)
        }
    }

    private func seekBarWithTicks(displayedTime: Double, maxTime: Double, theme: EarTheme) -> some View {
        let fraction = max(0, min(1, displayedTime / maxTime))

        return GeometryReader { geo in
            let width = max(1, geo.size.width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.24))
                    .frame(height: 4)

                // Sentence boundary ticks
                if controller.durationSec > 0 && !controller.sentences.isEmpty {
                    let step = max(1, controller.sentences.count / 48)
                    ForEach(Array(stride(from: 0, to: controller.sentences.count, by: step)), id: \.self) { idx in
                        let startSec = Double(controller.sentences[idx].startMs) / 1000.0
                        let pos = CGFloat(max(0, min(1, startSec / maxTime))) * width
                        Rectangle()
                            .fill(Color.white.opacity(0.55))
                            .frame(width: 1.5, height: 4)
                            .offset(x: pos)
                    }
                }

                Capsule()
                    .fill(theme.brand)
                    .frame(width: width * CGFloat(fraction), height: 4)

                Circle()
                    .fill(.white)
                    .frame(width: isScrubbing ? 12 : 9, height: isScrubbing ? 12 : 9)
                    .shadow(color: .black.opacity(0.45), radius: 2)
                    .offset(x: max(0, min(width - 9, width * CGFloat(fraction) - 4.5)))
            }
            .frame(height: 14)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isScrubbing = true
                        let ratio = max(0, min(1, value.location.x / width))
                        scrubTimeSec = Double(ratio) * maxTime
                    }
                    .onEnded { value in
                        let ratio = max(0, min(1, value.location.x / width))
                        let target = Double(ratio) * maxTime
                        scrubTimeSec = target
                        isScrubbing = false
                        controller.seek(to: target)
                    }
            )
        }
        .frame(height: 14)
    }

    private func glassIconButton(
        icon: EarIconName,
        isActive: Bool,
        disabled: Bool,
        help: String,
        theme: EarTheme,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            EarIcon(icon, size: 13)
                .foregroundStyle(
                    isActive
                        ? Color(red: 0x93 / 255, green: 0xC5 / 255, blue: 0xFD / 255)
                        : .white.opacity(disabled ? 0.35 : 0.92)
                )
                .frame(width: 28, height: 28)
                .background(
                    Circle().fill(
                        isActive
                            ? theme.brand.opacity(0.35)
                            : Color.white.opacity(0.14)
                    )
                )
                .overlay(
                    Circle().strokeBorder(
                        isActive ? theme.brand : Color.white.opacity(0.22),
                        lineWidth: 1
                    )
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
    }
}
