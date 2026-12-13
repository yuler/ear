import SwiftUI
import UIKit

/// 2D draggable CC caption over the video stage (fullscreen, or inline while the transcript
/// pane is off). Long-press enters Mask-style edit mode with a highlighted border, free 2D drag,
/// and an attached toolbar for font size, reset, and close. Stays in place when controls appear.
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
    @Binding var isFocused: Bool
    let brandColor: Color
    let copy: AppCopy
    /// A plain tap on the caption while unfocused still toggles the stage controls.
    let onTap: () -> Void
    let onClose: () -> Void

    @State private var position: CaptionPosition
    @State private var fontScale: Double
    @State private var captionSize: CGSize = CGSize(width: 220, height: 40)
    @State private var dragStartCenter: CGPoint?
    @State private var dragCenter: CGPoint?

    private static let stageCoordinateSpace = "videoCaptionStage"
    private static let toolbarWidth: CGFloat = 178
    private static let toolbarHeight: CGFloat = 30
    private static let nearTopThreshold: CGFloat = 42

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
        isFocused: Binding<Bool>,
        brandColor: Color,
        copy: AppCopy,
        onTap: @escaping () -> Void,
        onClose: @escaping () -> Void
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
        self._isFocused = isFocused
        self.brandColor = brandColor
        self.copy = copy
        self.onTap = onTap
        self.onClose = onClose
        _position = State(initialValue: CaptionPositionMath.loadPosition(surface))
        _fontScale = State(initialValue: CaptionFontScale.load())
    }

    private var isDragging: Bool { dragCenter != nil }

    private var maxBubbleWidth: CGFloat {
        let cap: CGFloat = isRegularWidth ? 680 : 520
        let available = stageSize.width - max(0, leadingInset) - max(0, trailingInset) - CaptionPositionMath.margin * 2
        return min(cap, max(160, available))
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        CaptionPositionMath.clampedCenter(
            point,
            stageSize: stageSize,
            captionSize: captionSize,
            topInset: topInset,
            bottomInset: bottomInset,
            leadingInset: leadingInset,
            trailingInset: trailingInset
        )
    }

    var body: some View {
        let stageW = max(1, stageSize.width)
        let stageH = max(1, stageSize.height)
        let baseCenter = CaptionPositionMath.center(
            for: position,
            stageSize: stageSize,
            captionSize: captionSize,
            topInset: topInset,
            bottomInset: bottomInset,
            leadingInset: leadingInset,
            trailingInset: trailingInset
        )
        let currentCenter = dragCenter ?? baseCenter

        let boxW = max(40, captionSize.width)
        let boxH = max(24, captionSize.height)
        let boxRight = currentCenter.x + boxW / 2
        let boxTop = currentCenter.y - boxH / 2
        let boxBottom = currentCenter.y + boxH / 2

        let isNearTop = boxTop < Self.nearTopThreshold
        let toolbarW = min(Self.toolbarWidth, max(148, stageW - 8))
        let toolbarLeft = min(max(4, boxRight - toolbarW), max(4, stageW - toolbarW - 4))
        let toolbarCenterX = toolbarLeft + toolbarW / 2
        let toolbarCenterY: CGFloat = isNearTop
            ? min(stageH - Self.toolbarHeight / 2 - 2, boxBottom + Self.toolbarHeight / 2 - 0.5)
            : max(Self.toolbarHeight / 2 + 2, boxTop - Self.toolbarHeight / 2 + 0.5)
        let toolbarFlushRight = abs((toolbarLeft + toolbarW) - boxRight) < 6 && boxW >= toolbarW - 8

        let activePosition = CaptionPositionMath.position(forCenter: currentCenter, stageSize: stageSize)

        ZStack {
            if isFocused {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        blurAndCommit()
                    }
            }

            VideoCaptionBubble(
                playbackTime: playbackTime,
                sentences: sentences,
                fallbackText: sentences.first?.text ?? copy.captionPlaceholder,
                fontSize: CaptionFontScale.fontSize(scale: fontScale, isRegularWidth: isRegularWidth),
                maxWidth: maxBubbleWidth,
                isFocused: isFocused,
                isNearTop: isNearTop,
                toolbarFlushRight: toolbarFlushRight,
                brandColor: brandColor
            )
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                if size.width > 0 && size.height > 0 {
                    captionSize = size
                }
            }
            .onTapGesture {
                if !isFocused {
                    onTap()
                }
            }
            .gesture(
                focusedDragGesture(baseCenter: baseCenter),
                including: isFocused ? .all : .none
            )
            .simultaneousGesture(
                longPressActivateAndDragGesture(baseCenter: baseCenter),
                including: isFocused ? .none : .all
            )
            .position(x: currentCenter.x, y: currentCenter.y)
            .animation(isDragging ? nil : .easeOut(duration: 0.16), value: currentCenter)

            if isFocused {
                if isDragging {
                    let pillY: CGFloat = isNearTop
                        ? min(stageH - 18, boxBottom + 18)
                        : max(18, boxTop - 18)
                    let pillX = min(max(64, currentCenter.x), max(64, stageW - 64))
                    activeCoordPill(for: activePosition)
                        .position(x: pillX, y: pillY)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                VideoCaptionToolbar(
                    fontScale: fontScale,
                    width: toolbarW,
                    height: Self.toolbarHeight,
                    isNearTop: isNearTop,
                    brandColor: brandColor,
                    copy: copy,
                    onDecreaseFont: {
                        fontScale = CaptionFontScale.save(
                            CaptionFontScale.stepped(fontScale, delta: -CaptionFontScale.step)
                        )
                    },
                    onIncreaseFont: {
                        fontScale = CaptionFontScale.save(
                            CaptionFontScale.stepped(fontScale, delta: CaptionFontScale.step)
                        )
                    },
                    onReset: {
                        position = CaptionPositionMath.resetPosition(for: surface)
                        fontScale = CaptionFontScale.save(CaptionFontScale.defaultScale)
                    },
                    onClose: {
                        isFocused = false
                        onClose()
                    }
                )
                .position(x: toolbarCenterX, y: toolbarCenterY)
                .opacity(isDragging ? 0 : 1)
                .allowsHitTesting(!isDragging)
            }
        }
        .frame(width: stageW, height: stageH)
        .coordinateSpace(name: Self.stageCoordinateSpace)
        .animation(.easeOut(duration: 0.16), value: isFocused)
        .animation(.easeOut(duration: 0.12), value: isDragging)
    }

    private func focusedDragGesture(baseCenter: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.stageCoordinateSpace))
            .onChanged { value in
                if dragStartCenter == nil {
                    dragStartCenter = baseCenter
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                let start = dragStartCenter ?? baseCenter
                dragCenter = clamp(CGPoint(
                    x: start.x + value.translation.width,
                    y: start.y + value.translation.height
                ))
            }
            .onEnded { value in
                let start = dragStartCenter ?? baseCenter
                let dropped = clamp(CGPoint(
                    x: start.x + value.translation.width,
                    y: start.y + value.translation.height
                ))
                commitDrop(dropped)
            }
    }

    private func longPressActivateAndDragGesture(baseCenter: CGPoint) -> some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.stageCoordinateSpace)))
            .onChanged { value in
                switch value {
                case .first:
                    break
                case .second(true, let drag):
                    if !isFocused {
                        isFocused = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                    if let drag {
                        let moved = abs(drag.translation.width) > 2 || abs(drag.translation.height) > 2
                        if moved || dragStartCenter != nil {
                            if dragStartCenter == nil {
                                dragStartCenter = baseCenter
                            }
                            let start = dragStartCenter ?? baseCenter
                            dragCenter = clamp(CGPoint(
                                x: start.x + drag.translation.width,
                                y: start.y + drag.translation.height
                            ))
                        }
                    }
                case .second(false, _):
                    break
                }
            }
            .onEnded { value in
                if case .second(true, let drag) = value, let drag, dragStartCenter != nil {
                    let start = dragStartCenter ?? baseCenter
                    let dropped = clamp(CGPoint(
                        x: start.x + drag.translation.width,
                        y: start.y + drag.translation.height
                    ))
                    commitDrop(dropped)
                } else {
                    dragStartCenter = nil
                    dragCenter = nil
                }
            }
    }

    private func commitDrop(_ dropped: CGPoint) {
        let next = CaptionPositionMath.position(forCenter: dropped, stageSize: stageSize)
        position = next
        CaptionPositionMath.savePosition(next, for: surface)
        dragStartCenter = nil
        dragCenter = nil
    }

    private func blurAndCommit() {
        if let dragCenter {
            commitDrop(dragCenter)
        }
        isFocused = false
    }

    private func activeCoordPill(for pos: CaptionPosition) -> some View {
        let xPct = Int((pos.xFraction * 100).rounded())
        let yPct = Int((pos.yFraction * 100).rounded())
        return HStack(spacing: 5) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 10, weight: .semibold))
            Text("\(xPct)%, \(yPct)%")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
        }
        .foregroundStyle(brandColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.black.opacity(0.84), in: Capsule())
        .overlay(Capsule().stroke(brandColor.opacity(0.9), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
    }
}

/// Caption pill for the active cue. Reads `playbackTime` locally so ~12.5 Hz ticks only re-render the pill.
/// While `isFocused`, holds the last non-empty cue (or fallback text) so gaps between cues never clear the box.
struct VideoCaptionBubble: View {
    let playbackTime: PlaybackTimeState
    let sentences: [Sentence]
    let fallbackText: String
    let fontSize: CGFloat
    let maxWidth: CGFloat
    let isFocused: Bool
    let isNearTop: Bool
    let toolbarFlushRight: Bool
    let brandColor: Color

    @State private var lastNonEmptyText: String?

    var body: some View {
        let activeText = CaptionPlayback.activeSubtitleText(in: sentences, at: playbackTime.currentTimeSec)
        let displayText = activeText ?? (isFocused ? (lastNonEmptyText ?? fallbackText) : nil)
        let shape = bubbleShape

        Group {
            if let displayText {
                Text(displayText)
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frame(maxWidth: maxWidth)
                    .background(shape.fill(.black.opacity(0.68)))
                    .overlay {
                        if isFocused {
                            shape
                                .stroke(brandColor.opacity(0.92), lineWidth: 1.5)
                                .shadow(color: brandColor.opacity(0.35), radius: 4)
                        }
                    }
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                    .contentShape(shape)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.14), value: displayText)
        .onChange(of: activeText, initial: true) { _, next in
            if let next, !next.isEmpty {
                lastNonEmptyText = next
            }
        }
    }

    private var bubbleShape: UnevenRoundedRectangle {
        let r: CGFloat = 10
        if !isFocused || !toolbarFlushRight {
            return UnevenRoundedRectangle(
                topLeadingRadius: r,
                bottomLeadingRadius: r,
                bottomTrailingRadius: r,
                topTrailingRadius: r,
                style: .continuous
            )
        }
        return UnevenRoundedRectangle(
            topLeadingRadius: r,
            bottomLeadingRadius: r,
            bottomTrailingRadius: isNearTop ? 0 : r,
            topTrailingRadius: isNearTop ? r : 0,
            style: .continuous
        )
    }
}

/// Attached tab toolbar for caption edit mode, matching `SubtitleBlockerToolbar`.
private struct VideoCaptionToolbar: View {
    let fontScale: Double
    let width: CGFloat
    let height: CGFloat
    let isNearTop: Bool
    let brandColor: Color
    let copy: AppCopy
    let onDecreaseFont: () -> Void
    let onIncreaseFont: () -> Void
    let onReset: () -> Void
    let onClose: () -> Void

    private var canDecrease: Bool { fontScale > CaptionFontScale.minScale + 0.001 }
    private var canIncrease: Bool { fontScale < CaptionFontScale.maxScale - 0.001 }

    var body: some View {
        let tabShape = UnevenRoundedRectangle(
            topLeadingRadius: isNearTop ? 0 : 10,
            bottomLeadingRadius: isNearTop ? 10 : 0,
            bottomTrailingRadius: isNearTop ? 10 : 0,
            topTrailingRadius: isNearTop ? 0 : 10,
            style: .continuous
        )

        HStack(spacing: 5) {
            Button {
                onDecreaseFont()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarText("A-", enabled: canDecrease)
            }
            .buttonStyle(.plain)
            .disabled(!canDecrease)
            .accessibilityLabel(copy.decreaseCaptionSize)

            Text("\(Int((fontScale * 100).rounded()))%")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
                .frame(minWidth: 32, alignment: .center)

            Button {
                onIncreaseFont()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarText("A+", enabled: canIncrease)
            }
            .buttonStyle(.plain)
            .disabled(!canIncrease)
            .accessibilityLabel(copy.increaseCaptionSize)

            Spacer(minLength: 2)

            Button {
                onReset()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarIcon("arrow.counterclockwise")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.resetCaption)

            Button {
                onClose()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarIcon("xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.hideSubtitles)
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: height)
        .background(Color.black.opacity(0.86), in: tabShape)
        .overlay(tabShape.stroke(brandColor.opacity(0.88), lineWidth: 1.25))
    }

    private func toolbarText(_ title: String, enabled: Bool) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white.opacity(enabled ? 0.9 : 0.35))
            .frame(width: 24, height: 22)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(.white.opacity(0.16), lineWidth: 0.75)
            )
    }

    private func toolbarIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.8))
            .frame(width: 22, height: 22)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(.white.opacity(0.16), lineWidth: 0.75)
            )
    }
}
