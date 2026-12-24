import SwiftUI

/// Center 3-button Liquid Glass transport, ±10s SeekBurstHud pill,
/// and casting / audio-only / missing-media stages extracted from `VideoStageView.swift`.
struct VideoStageCenterTransport: View {
    let controller: PlayerController
    let onWakeChrome: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Button {
                onWakeChrome()
                controller.prevSentence()
            } label: {
                EarIcon(.skipBack, size: 17)
                    .foregroundStyle(.white.opacity(controller.sentences.isEmpty ? 0.35 : 0.94))
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.36), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(controller.sentences.isEmpty)
            .help(L("player.prev_sentence"))

            Button {
                onWakeChrome()
                controller.togglePlay()
            } label: {
                EarIcon(controller.isPlaying ? .pause : .play, size: 22)
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(Color.black.opacity(0.42), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
                    .shadow(color: .black.opacity(0.38), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
            .help(L("player.play_pause"))

            Button {
                onWakeChrome()
                controller.nextSentence()
            } label: {
                EarIcon(.skipForward, size: 17)
                    .foregroundStyle(.white.opacity(controller.sentences.isEmpty ? 0.35 : 0.94))
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.36), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(controller.sentences.isEmpty)
            .help(L("player.next_sentence"))
        }
    }
}

struct VideoStageSeekBurstOverlay: View {
    let direction: Int

    var body: some View {
        HStack {
            if direction < 0 {
                pill(label: L("player.seek_back_10"), icon: .skipBack)
                    .padding(.leading, 44)
                Spacer()
            } else {
                Spacer()
                pill(label: L("player.seek_forward_10"), icon: .skipForward)
                    .padding(.trailing, 44)
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
        .allowsHitTesting(false)
    }

    private func pill(label: String, icon: EarIconName) -> some View {
        HStack(spacing: 6) {
            EarIcon(icon, size: 14)
            Text(label)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.68), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
    }
}

struct VideoStageCastingOverlay: View {
    let controller: PlayerController
    let theme: EarTheme
    @Binding var castPopoverPresented: Bool

    var body: some View {
        ZStack {
            Color.black
                .overlay {
                    if let posterURL = controller.posterURL {
                        PosterThumbnailView(url: posterURL, cornerRadius: 0)
                            .blur(radius: 26)
                            .scaleEffect(1.12)
                            .opacity(0.45)
                    }
                }
                .overlay(Color.black.opacity(0.55))
                .clipped()

            VStack(spacing: 14) {
                EarIcon(.cast, size: 28)
                    .foregroundStyle(theme.brand)

                Text(String(format: L("cast.casting_to"), controller.castingDeviceName ?? "TV"))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    Button {
                        castPopoverPresented = true
                    } label: {
                        Text(L("cast.switch_device"))
                            .font(.callout.weight(.medium))
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        controller.stopCasting()
                    } label: {
                        Text(L("cast.stop"))
                            .font(.callout.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.brand)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(.white.opacity(0.16), lineWidth: 1)
            )
            .environment(\.colorScheme, .dark)
        }
    }
}

struct VideoStageAudioPosterView: View {
    let controller: PlayerController

    var body: some View {
        ZStack {
            if let posterURL = controller.posterURL {
                PosterThumbnailView(url: posterURL, cornerRadius: 0)
                    .blur(radius: 36)
                    .opacity(0.35)
                    .scaleEffect(1.15)
            }

            VStack(spacing: 16) {
                PosterThumbnailView(url: controller.posterURL, cornerRadius: 14)
                    .frame(maxWidth: 340)
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
                    .onTapGesture {
                        controller.togglePlay()
                    }

                HStack(spacing: 8) {
                    EarIcon(.headphones, size: 14)
                        .foregroundStyle(EarTheme.brandBlue)
                    Text(L("player.audio_only_badge"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.1), in: Capsule())
            }
            .padding(24)
        }
    }
}
