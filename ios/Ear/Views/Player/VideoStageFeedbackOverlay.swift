import SwiftUI

struct SeekBurstFeedback: Equatable {
    let isForward: Bool
    let totalSeconds: Int
    let pulseId: Int
    let tapLocation: CGPoint?
}

struct FullscreenHUDFeedback: Equatable {
    let side: FullscreenVerticalControlSide
    let level: Float
}

/// Visual feedback overlays for YouTube-style double-tap ±10s seek ripples, 2x long-press boost, and brightness/volume HUD.
struct VideoStageFeedbackOverlay: View {
    let seekBurst: SeekBurstFeedback?
    let isBoosted2x: Bool
    let hudFeedback: FullscreenHUDFeedback?
    let topInset: CGFloat
    var leadingInset: CGFloat = 0
    var trailingInset: CGFloat = 0
    let brandColor: Color
    let speedBoostLabel: String

    var body: some View {
        ZStack {
            if let burst = seekBurst {
                YouTubeSeekRippleView(burst: burst, topInset: topInset)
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
                    .padding(.top, max(12, topInset) + 10)

                    Spacer(minLength: 0)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            if let hud = hudFeedback {
                sideHUD(hud)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.16), value: seekBurst == nil)
        .animation(.easeOut(duration: 0.16), value: isBoosted2x)
        .animation(.easeOut(duration: 0.12), value: hudFeedback)
    }

    /// Brightness sits on the left edge, volume on the right, vertically centered in the visible video area.
    private func sideHUD(_ hud: FullscreenHUDFeedback) -> some View {
        GeometryReader { geo in
            let safeTop = min(max(0, topInset), geo.size.height)
            let visibleH = max(0, geo.size.height - safeTop)
            let trackHeight = min(120, max(44, visibleH * 0.42))
            let isBrightness = hud.side == .brightness

            HStack(spacing: 0) {
                if !isBrightness { Spacer(minLength: 0) }
                VerticalLevelHUD(
                    icon: Self.hudIcon(hud),
                    level: hud.level,
                    trackHeight: trackHeight,
                    brandColor: brandColor
                )
                if isBrightness { Spacer(minLength: 0) }
            }
            .padding(.leading, 24 + leadingInset)
            .padding(.trailing, 24 + trailingInset)
            .frame(width: geo.size.width, height: visibleH)
            .offset(y: safeTop)
        }
    }

    private static func hudIcon(_ hud: FullscreenHUDFeedback) -> String {
        switch hud.side {
        case .brightness:
            return hud.level < 0.35 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if hud.level <= 0.01 { return "speaker.slash.fill" }
            if hud.level < 0.45 { return "speaker.wave.1.fill" }
            return "speaker.wave.2.fill"
        }
    }
}

/// Vertical capsule level indicator: icon on top, track filling bottom-to-top with the brand color.
private struct VerticalLevelHUD: View {
    let icon: String
    let level: Float
    let trackHeight: CGFloat
    let brandColor: Color

    var body: some View {
        let ratio = CGFloat(min(1, max(0, level)))

        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 18)

            ZStack(alignment: .bottom) {
                Capsule().fill(.white.opacity(0.25))
                Capsule()
                    .fill(brandColor)
                    .frame(height: trackHeight * ratio)
            }
            .frame(width: 6, height: trackHeight)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 12)
        .background(.black.opacity(0.72), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 0.75))
    }
}

/// YouTube-style curved side arc with a tap-origin expanding ripple and 3 sequential wave chevrons.
private struct YouTubeSeekRippleView: View {
    let burst: SeekBurstFeedback
    let topInset: CGFloat

    @State private var rippleProgress: CGFloat = 0
    @State private var wavePhase: Int = 0
    @State private var waveTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let safeTop = max(0, topInset)
            let visibleH = max(1, h - safeTop)
            let arcWidth = w * 0.46
            let maxRippleDiameter = hypot(arcWidth, visibleH) * 1.45

            let defaultX = burst.isForward ? w * 0.78 : w * 0.22
            let defaultY = safeTop + visibleH * 0.5
            let originX = burst.tapLocation?.x ?? defaultX
            let originY = burst.tapLocation?.y ?? defaultY
            let labelX = burst.isForward ? w * 0.77 : w * 0.23
            let labelY = safeTop + visibleH * 0.5
            let isCompact = visibleH < 170

            ZStack {
                SeekSideArcShape(isForward: burst.isForward, topInset: safeTop)
                    .fill(.white.opacity(0.14))

                Circle()
                    .fill(.white.opacity(Double(max(0, 0.34 * (1.0 - rippleProgress)))))
                    .frame(
                        width: max(28, maxRippleDiameter * (0.12 + 0.88 * rippleProgress)),
                        height: max(28, maxRippleDiameter * (0.12 + 0.88 * rippleProgress))
                    )
                    .position(x: originX, y: originY)
                    .clipShape(SeekSideArcShape(isForward: burst.isForward, topInset: safeTop))

                VStack(spacing: isCompact ? 3 : 6) {
                    HStack(spacing: isCompact ? -2 : -1) {
                        ForEach(0..<3, id: \.self) { index in
                            let step = burst.isForward ? index : (2 - index)
                            let lit = wavePhase == step
                            Image(systemName: burst.isForward ? "chevron.right" : "chevron.left")
                                .font(.system(size: isCompact ? 13 : 16, weight: .bold))
                                .foregroundStyle(.white.opacity(lit ? 1.0 : 0.32))
                                .scaleEffect(lit ? 1.12 : 0.94)
                                .animation(.easeOut(duration: 0.14), value: wavePhase)
                        }
                    }

                    Text("\(burst.totalSeconds)s")
                        .font(.system(size: isCompact ? 12 : 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                }
                .position(x: labelX, y: labelY)
            }
        }
        .onAppear {
            triggerPulse()
        }
        .onChange(of: burst.pulseId) { _, _ in
            triggerPulse()
        }
        .onDisappear {
            waveTask?.cancel()
        }
    }

    private func triggerPulse() {
        rippleProgress = 0
        withAnimation(.easeOut(duration: 0.56)) {
            rippleProgress = 1
        }

        waveTask?.cancel()
        wavePhase = 0
        waveTask = Task {
            for phase in 1...2 {
                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    wavePhase = phase
                }
            }
        }
    }
}

/// Curved half-oval overlay on the left or right edge of the video stage, matching YouTube's seek zone.
private struct SeekSideArcShape: Shape {
    let isForward: Bool
    let topInset: CGFloat

    func path(in rect: CGRect) -> Path {
        let top = min(rect.maxY, max(rect.minY, topInset))
        let bottom = rect.maxY
        let midY = (top + bottom) * 0.5
        let edgeInset = rect.width * 0.42
        let curveBulge = rect.width * 0.14

        var path = Path()
        if isForward {
            let innerX = rect.maxX - edgeInset
            path.move(to: CGPoint(x: rect.maxX, y: top))
            path.addLine(to: CGPoint(x: innerX + curveBulge, y: top))
            path.addQuadCurve(
                to: CGPoint(x: innerX + curveBulge, y: bottom),
                control: CGPoint(x: innerX - curveBulge, y: midY)
            )
            path.addLine(to: CGPoint(x: rect.maxX, y: bottom))
            path.closeSubpath()
        } else {
            let innerX = rect.minX + edgeInset
            path.move(to: CGPoint(x: rect.minX, y: top))
            path.addLine(to: CGPoint(x: innerX - curveBulge, y: top))
            path.addQuadCurve(
                to: CGPoint(x: innerX - curveBulge, y: bottom),
                control: CGPoint(x: innerX + curveBulge, y: midY)
            )
            path.addLine(to: CGPoint(x: rect.minX, y: bottom))
            path.closeSubpath()
        }
        return path
    }
}
