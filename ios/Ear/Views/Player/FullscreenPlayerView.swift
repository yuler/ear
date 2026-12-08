// System volume bridge & orientation/brightness controller: ios/Ear/Views/Player/FullscreenSystemControls.swift
import AVFoundation
import SwiftUI
import UIKit

struct FullscreenPlayerView: View {
    let session: PlayerSession
    let item: MirrorItemView?
    let theme: EarTheme
    let copy: AppCopy

    @Environment(\.dismiss) private var dismiss

    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var seekBurst: SeekBurstFeedback?
    @State private var seekBurstTask: Task<Void, Never>?
    @State private var blockerFocused = false
    @State private var blockerIntensity = SubtitleBlockerIntensity.load()
    @State private var seekBarFrame: CGRect = .zero

    @State private var verticalControlSide: FullscreenVerticalControlSide?
    @State private var verticalControlStartLevel: Float = 0.5
    @State private var verticalControlRejected = false
    @State private var hudFeedback: FullscreenHUDFeedback?
    @State private var hudHideTask: Task<Void, Never>?
    @State private var volumeBridge = SystemVolumeBridge()

    private var isPortraitVideo: Bool { PlayerLayoutMath.isPortraitMedia(item?.mediaAspect) }
    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }
    private var showOverlay: Bool { !blockerFocused && !session.isBoosted2x && controlsVisible }

    var body: some View {
        GeometryReader { geo in
            let safeTop = geo.safeAreaInsets.top
            let safeBottom = geo.safeAreaInsets.bottom
            let safeLeading = geo.safeAreaInsets.leading
            let safeTrailing = geo.safeAreaInsets.trailing

            ZStack {
                Color.black.ignoresSafeArea()

                // Hidden MPVolumeView bridge for programmatic system volume adjustment.
                HiddenSystemVolumeView(bridge: volumeBridge)
                    .frame(width: 1, height: 1)
                    .opacity(0.001)
                    .allowsHitTesting(false)

                InlineAVPlayerLayerView(
                    player: session.player,
                    videoGravity: .resizeAspect,
                    allowsPiP: !isAudioOnly,
                    pipController: session.pipController,
                    pipSurface: .fullscreen
                )
                .ignoresSafeArea()

                VideoStageGestureLayer(
                    enabled: !blockerFocused,
                    onSingleTap: handleSingleTap,
                    onDoubleTap: handleDoubleTap,
                    onLongPressChanged: handleLongPressChanged
                )
                .ignoresSafeArea()

                if !isAudioOnly && session.studyState.blockerEnabled {
                    SubtitleBlockerOverlay(
                        player: session.player,
                        committedRect: session.studyState.blockerRect,
                        isFocused: $blockerFocused,
                        intensity: $blockerIntensity,
                        overlayTopInset: safeTop,
                        brandColor: theme.brand,
                        copy: copy,
                        onCommitRect: { session.commitBlockerRect($0) },
                        onCommitIntensity: { val in
                            blockerIntensity = SubtitleBlockerIntensity.save(val)
                        },
                        onReset: {
                            blockerIntensity = SubtitleBlockerIntensity.save(SubtitleBlockerIntensity.defaultValue)
                            session.commitBlockerRect(.defaultRect)
                        },
                        onClose: {
                            blockerFocused = false
                            session.setBlockerEnabled(false)
                        }
                    )
                    .zIndex(blockerFocused ? 20 : 0)
                }

                VideoStageFeedbackOverlay(
                    seekBurst: seekBurst,
                    isBoosted2x: session.isBoosted2x,
                    hudFeedback: hudFeedback,
                    topInset: max(12, safeTop),
                    brandColor: theme.brand,
                    speedBoostLabel: copy.speedBoost2x
                )

                if showOverlay {
                    Button {
                        session.togglePlay()
                        bumpAutoHide()
                    } label: {
                        Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 60, height: 60)
                            .background(theme.brand, in: Circle())
                            .shadow(color: .black.opacity(0.4), radius: 10, y: 3)
                    }
                    .accessibilityLabel(session.isPlaying ? copy.pause : copy.play)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }

                VStack(spacing: 0) {
                    if showOverlay {
                        topBar(topInset: max(12, safeTop), leadingInset: safeLeading, trailingInset: safeTrailing)
                            .transition(.opacity)
                    }

                    Spacer(minLength: 0)

                    if showOverlay {
                        bottomBar(bottomInset: max(12, safeBottom), leadingInset: safeLeading, trailingInset: safeTrailing)
                            .transition(.opacity)
                    }
                }
                .ignoresSafeArea()
            }
            .gesture(
                verticalBrightnessVolumeGesture(containerFrame: geo.frame(in: .global)),
                including: blockerFocused ? .subviews : .all
            )
            .animation(.easeOut(duration: 0.2), value: showOverlay)
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            FullscreenDeviceController.requestOrientation(enteringFullscreen: true, isPortraitVideo: isPortraitVideo)
            if session.isPlaying {
                scheduleAutoHide()
            }
        }
        .onChange(of: session.isPlaying) { _, playing in
            if playing {
                scheduleAutoHide()
            } else {
                hideTask?.cancel()
                controlsVisible = true
            }
        }
        .onDisappear {
            hideTask?.cancel()
            seekBurstTask?.cancel()
            hudHideTask?.cancel()
            session.setTempSpeedBoost(false)
            FullscreenDeviceController.requestOrientation(enteringFullscreen: false, isPortraitVideo: isPortraitVideo)
        }
    }

    private func topBar(topInset: CGFloat, leadingInset: CGFloat, trailingInset: CGFloat) -> some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.75))
                    .environment(\.colorScheme, .dark)
            }
            .accessibilityLabel(copy.exitFullscreen)

            Text(item?.title ?? copy.videoInfo)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                session.cycleRate()
                bumpAutoHide()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                Text(session.rate.label)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(session.rate != .x1_0 ? theme.brand : .white)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75))
                    .environment(\.colorScheme, .dark)
            }
        }
        .padding(.leading, max(16, leadingInset + 12))
        .padding(.trailing, max(16, trailingInset + 12))
        .padding(.top, topInset)
        .padding(.bottom, 18)
        .background {
            LinearGradient(
                colors: [.black.opacity(0.75), .black.opacity(0.28), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    private func bottomBar(bottomInset: CGFloat, leadingInset: CGFloat, trailingInset: CGFloat) -> some View {
        VStack(spacing: 8) {
            VideoSeekBar(
                currentTimeSec: session.currentTimeSec,
                durationSec: session.durationSec,
                sentences: session.sentences,
                showSentencePreview: !session.maskAll,
                brandColor: theme.brand,
                onSeek: { sec in
                    session.seek(to: sec)
                    bumpAutoHide()
                }
            )
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .global)
                    Color.clear
                        .onAppear { seekBarFrame = frame }
                        .onChange(of: frame) { _, newFrame in
                            seekBarFrame = newFrame
                        }
                        .onDisappear { seekBarFrame = .zero }
                }
            }

            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Text(CaptionSegmentation.formatTime(Int(max(0, session.currentTimeSec) * 1000)))
                        .foregroundStyle(.white.opacity(0.95))
                    Text("/")
                        .foregroundStyle(.white.opacity(0.45))
                    Text(CaptionSegmentation.formatTime(Int(max(0, session.durationSec) * 1000)))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .monospacedDigit()

                Spacer(minLength: 0)

                if !isAudioOnly {
                    Button {
                        if session.studyState.blockerEnabled {
                            blockerFocused = false
                            session.setBlockerEnabled(false)
                            bumpAutoHide()
                        } else {
                            session.setBlockerEnabled(true)
                            blockerFocused = true
                            hideTask?.cancel()
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Image(systemName: session.studyState.blockerEnabled ? "rectangle.bottomhalf.inset.filled" : "rectangle.dashed")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(session.studyState.blockerEnabled ? theme.brand : .white.opacity(0.9))
                            .frame(width: 32, height: 32)
                            .background(.white.opacity(session.studyState.blockerEnabled ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .accessibilityLabel(copy.subtitleBlocker)
                }

                Button {
                    session.toggleMute()
                    bumpAutoHide()
                } label: {
                    Image(systemName: session.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(session.isMuted ? theme.brand : .white.opacity(0.9))
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(session.isMuted ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityLabel(session.isMuted ? copy.unmute : copy.mute)

                if !isAudioOnly && session.pipController.isSupported {
                    Button {
                        session.pipController.togglePiP()
                        bumpAutoHide()
                    } label: {
                        Image(systemName: session.pipController.isActive ? "pip.exit" : "pip.enter")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(session.pipController.isActive ? theme.brand : .white.opacity(0.9))
                            .frame(width: 32, height: 32)
                            .background(.white.opacity(session.pipController.isActive ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .disabled(!session.pipController.isPossible && !session.pipController.isActive)
                    .opacity((session.pipController.isPossible || session.pipController.isActive) ? 1 : 0.45)
                    .accessibilityLabel(copy.pictureInPicture)
                }

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityLabel(copy.exitFullscreen)
            }
        }
        .padding(.leading, max(16, leadingInset + 12))
        .padding(.trailing, max(16, trailingInset + 12))
        .padding(.top, 20)
        .padding(.bottom, bottomInset)
        .background {
            LinearGradient(
                colors: [.clear, .black.opacity(0.5), .black.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    // MARK: - Gestures

    /// `containerFrame` is the fullscreen container in global coordinates, matching the drag's
    /// `.global` start locations (also used by the global `seekBarFrame` exclusion check).
    private func verticalBrightnessVolumeGesture(containerFrame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { value in
                if verticalControlSide == nil && !verticalControlRejected {
                    if seekBarFrame.contains(value.startLocation) {
                        verticalControlRejected = true
                        return
                    }
                    let dy = abs(value.translation.height)
                    let dx = abs(value.translation.width)
                    guard dy >= dx * 1.2 else {
                        verticalControlRejected = true
                        return
                    }
                    // Convert the global start x into the container's local x so landscape
                    // safe-area insets do not skew the brightness/volume midpoint.
                    let side = PlayerGestureMath.fullscreenVerticalSide(
                        globalLocationX: value.startLocation.x,
                        containerGlobalMinX: containerFrame.minX,
                        containerWidth: max(1, containerFrame.width)
                    )
                    verticalControlSide = side
                    switch side {
                    case .brightness:
                        verticalControlStartLevel = FullscreenDeviceController.currentScreenBrightness()
                    case .volume:
                        verticalControlStartLevel = volumeBridge.currentVolume()
                    }
                }

                guard let side = verticalControlSide else { return }
                let nextLevel = PlayerGestureMath.adjustedLevel(
                    startLevel: verticalControlStartLevel,
                    translationY: value.translation.height
                )
                switch side {
                case .brightness:
                    FullscreenDeviceController.setScreenBrightness(nextLevel)
                case .volume:
                    volumeBridge.setVolume(nextLevel)
                }
                hudFeedback = FullscreenHUDFeedback(side: side, level: nextLevel)
                hudHideTask?.cancel()
            }
            .onEnded { _ in
                verticalControlSide = nil
                verticalControlRejected = false
                hudHideTask?.cancel()
                hudHideTask = Task {
                    try? await Task.sleep(for: .milliseconds(650))
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        hudFeedback = nil
                    }
                }
            }
    }

    private func handleSingleTap() {
        controlsVisible.toggle()
        if controlsVisible && session.isPlaying {
            scheduleAutoHide()
        } else {
            hideTask?.cancel()
        }
    }

    private func handleDoubleTap(_ zone: DoubleTapSeekZone) {
        switch zone {
        case .backward:
            triggerSeekBurst(isForward: false)
        case .forward:
            triggerSeekBurst(isForward: true)
        case .center:
            session.togglePlay()
            bumpAutoHide()
        }
    }

    private func triggerSeekBurst(isForward: Bool) {
        let delta = isForward ? PlayerGestureMath.seekDeltaSeconds : -PlayerGestureMath.seekDeltaSeconds
        session.seek(by: delta)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        let step = Int(PlayerGestureMath.seekDeltaSeconds)
        if let existing = seekBurst, existing.isForward == isForward {
            seekBurst = SeekBurstFeedback(
                isForward: isForward,
                totalSeconds: existing.totalSeconds + step,
                pulseId: existing.pulseId + 1
            )
        } else {
            seekBurst = SeekBurstFeedback(isForward: isForward, totalSeconds: step, pulseId: 1)
        }

        seekBurstTask?.cancel()
        seekBurstTask = Task {
            try? await Task.sleep(for: .milliseconds(720))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                seekBurst = nil
            }
        }
    }

    private func handleLongPressChanged(_ active: Bool) {
        if active {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        session.setTempSpeedBoost(active)
    }

    private func bumpAutoHide() {
        if session.isPlaying {
            controlsVisible = true
            scheduleAutoHide()
        }
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3.0))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if session.isPlaying {
                    controlsVisible = false
                }
            }
        }
    }
}
