import SwiftUI

struct SeekBurstFeedback: Equatable {
    let isForward: Bool
    let totalSeconds: Int
    let pulseId: Int
}

struct FullscreenHUDFeedback: Equatable {
    let side: FullscreenVerticalControlSide
    let level: Float
}

/// Visual feedback overlays for double-tap ±10s seek bursts, 2x long-press boost, and brightness/volume HUD.
struct VideoStageFeedbackOverlay: View {
    let seekBurst: SeekBurstFeedback?
    let isBoosted2x: Bool
    let hudFeedback: FullscreenHUDFeedback?
    let topInset: CGFloat
    let brandColor: Color
    let speedBoostLabel: String

    var body: some View {
        ZStack {
            if let burst = seekBurst {
                seekBurstView(burst)
                    .transition(.opacity)
            }

            if isBoosted2x {
                VStack {
                    HStack(spacing: 6) {
                        Image(systemName: "forward.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(brandColor)
                        Text(speedBoostLabel)
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.72), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75))
                    .padding(.top, topInset + 10)

                    Spacer(minLength: 0)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            if let hud = hudFeedback {
                hudPillView(hud)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.16), value: seekBurst)
        .animation(.easeOut(duration: 0.16), value: isBoosted2x)
        .animation(.easeOut(duration: 0.12), value: hudFeedback)
    }

    private func seekBurstView(_ burst: SeekBurstFeedback) -> some View {
        HStack(spacing: 0) {
            if burst.isForward {
                Spacer(minLength: 0)
            }

            ZStack {
                Circle()
                    .fill(.white.opacity(0.16))
                    .frame(width: 130, height: 130)
                    .scaleEffect(1.15)
                    .offset(x: burst.isForward ? 26 : -26)

                VStack(spacing: 4) {
                    Image(systemName: burst.isForward ? "goforward.10" : "gobackward.10")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(burst.isForward ? "+\(burst.totalSeconds)s" : "-\(burst.totalSeconds)s")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .padding(.top, topInset * 0.5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(width: 140)

            if !burst.isForward {
                Spacer(minLength: 0)
            }
        }
    }

    private func hudPillView(_ hud: FullscreenHUDFeedback) -> some View {
        let icon: String = {
            switch hud.side {
            case .brightness:
                return hud.level < 0.35 ? "sun.min.fill" : "sun.max.fill"
            case .volume:
                if hud.level <= 0.01 { return "speaker.slash.fill" }
                if hud.level < 0.45 { return "speaker.wave.1.fill" }
                return "speaker.wave.2.fill"
            }
        }()
        let pct = Int((hud.level * 100).rounded())

        return HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 20)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule()
                        .fill(brandColor)
                        .frame(width: geo.size.width * CGFloat(hud.level))
                }
            }
            .frame(width: 96, height: 5)

            Text("\(pct)%")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.black.opacity(0.76), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 0.75))
    }
}
