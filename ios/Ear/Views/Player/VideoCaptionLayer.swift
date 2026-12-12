import SwiftUI

/// Vertically draggable CC caption over the video stage (fullscreen, or inline while the transcript
/// pane is off). The position is stored per surface; while the bottom bar is visible the caption
/// temporarily moves up only if it would overlap the bar.
struct VideoCaptionLayer: View {
    let playbackTime: PlaybackTimeState
    let sentences: [Sentence]
    let surface: CaptionPositionSurface
    let stageSize: CGSize
    let topInset: CGFloat
    let bottomInset: CGFloat
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let isRegularWidth: Bool
    /// Top edge of the visible bottom control bar in stage coordinates; nil while it is hidden.
    let barTopY: CGFloat?
    /// A plain tap on the caption still toggles the stage controls.
    let onTap: () -> Void

    @State private var fraction: Double
    @State private var captionHeight: CGFloat = 40
    /// Resets to 0 when the drag ends or is cancelled, so an interrupted drag never sticks.
    @GestureState private var dragTranslation: CGFloat = 0

    init(
        playbackTime: PlaybackTimeState,
        sentences: [Sentence],
        surface: CaptionPositionSurface,
        stageSize: CGSize,
        topInset: CGFloat,
        bottomInset: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        isRegularWidth: Bool,
        barTopY: CGFloat?,
        onTap: @escaping () -> Void
    ) {
        self.playbackTime = playbackTime
        self.sentences = sentences
        self.surface = surface
        self.stageSize = stageSize
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.leadingInset = leadingInset
        self.trailingInset = trailingInset
        self.isRegularWidth = isRegularWidth
        self.barTopY = barTopY
        self.onTap = onTap
        _fraction = State(initialValue: CaptionPositionMath.load(surface))
    }

    private var isDragging: Bool { dragTranslation != 0 }

    private func clamp(_ y: CGFloat) -> CGFloat {
        CaptionPositionMath.clampedCenterY(
            y,
            stageHeight: stageSize.height,
            captionHeight: captionHeight,
            topInset: topInset,
            bottomInset: bottomInset
        )
    }

    var body: some View {
        let base = CaptionPositionMath.centerY(
            fraction: fraction,
            stageHeight: stageSize.height,
            captionHeight: captionHeight,
            topInset: topInset,
            bottomInset: bottomInset
        )
        let centerY = isDragging
            ? clamp(base + dragTranslation)
            : CaptionPositionMath.centerYAvoidingBar(base, captionHeight: captionHeight, barTopY: barTopY)

        VideoCaptionBubble(
            playbackTime: playbackTime,
            sentences: sentences,
            leadingInset: leadingInset,
            trailingInset: trailingInset,
            isRegularWidth: isRegularWidth
        )
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if height > 0 { captionHeight = height }
        }
        // Only the drawn pill hit-tests, so brightness/volume pans still work beside it.
        .onTapGesture(perform: onTap)
        .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .local)
                .updating($dragTranslation) { value, state, _ in
                    state = value.translation.height
                }
                .onEnded { value in
                    let dropped = clamp(base + value.translation.height)
                    fraction = CaptionPositionMath.fraction(forCenterY: dropped, stageHeight: stageSize.height)
                    CaptionPositionMath.save(fraction, for: surface)
                }
        )
        .position(x: stageSize.width / 2, y: centerY)
        .animation(isDragging ? nil : .easeOut(duration: 0.2), value: centerY)
        .frame(width: stageSize.width, height: stageSize.height)
    }
}

/// Caption pill for the active cue. Reads `playbackTime` locally so ~12.5 Hz ticks only re-render the pill.
struct VideoCaptionBubble: View {
    let playbackTime: PlaybackTimeState
    let sentences: [Sentence]
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let isRegularWidth: Bool

    var body: some View {
        let text = CaptionPlayback.activeSubtitleText(in: sentences, at: playbackTime.currentTimeSec)
        Group {
            if let text {
                Text(text)
                    .font(.system(size: isRegularWidth ? 20 : 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.black.opacity(0.68))
                    )
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                    .frame(maxWidth: isRegularWidth ? 680 : 520)
                    .padding(.leading, max(16, leadingInset + 12))
                    .padding(.trailing, max(16, trailingInset + 12))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.14), value: text)
    }
}
