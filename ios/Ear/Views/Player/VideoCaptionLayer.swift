// Attached tab toolbar: ios/Ear/Views/Player/VideoCaptionToolbar.swift
import SwiftUI
import UIKit

/// 2D draggable CC caption over the video stage (fullscreen, or inline while the transcript
/// pane is off). Long-press enters Mask-style edit mode with a highlighted border, free 2D drag,
/// and an attached toolbar for font size, reset, and close. Stays in place when controls appear.
struct VideoCaptionLayer: View {
    let playbackTime: PlaybackTimeState
    let sentences: [Sentence]
    let showBilingual: Bool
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

    private enum LongPressDragPhase: Equatable {
        case idle
        case pressing
        case active
    }

    @State private var position: CaptionPosition
    @State private var fontScale: Double
    @State private var captionSize: CGSize = CGSize(width: 220, height: 40)
    @State private var dragStartCenter: CGPoint?
    @State private var dragCenter: CGPoint?
    @State private var snappedCenterX = false
    @GestureState private var longPressPhase: LongPressDragPhase = .idle

    private static let stageCoordinateSpace = "videoCaptionStage"
    private static let toolbarHeight: CGFloat = 30

    init(
        playbackTime: PlaybackTimeState,
        sentences: [Sentence],
        showBilingual: Bool = true,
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
        self.showBilingual = showBilingual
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

    private func snapped(_ point: CGPoint) -> CaptionPositionMath.DragSnapResult {
        CaptionPositionMath.snappedDragCenter(
            point,
            stageSize: stageSize,
            captionSize: captionSize,
            topInset: topInset,
            bottomInset: bottomInset,
            leadingInset: leadingInset,
            trailingInset: trailingInset
        )
    }

    private func applyDrag(_ raw: CGPoint) {
        let result = snapped(raw)
        if result.snappedCenterX && !snappedCenterX {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        snappedCenterX = result.snappedCenterX
        dragCenter = result.center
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
        let chrome = CaptionPositionMath.editChromeLayout(
            boxCenter: currentCenter,
            boxSize: captionSize,
            stageSize: stageSize,
            topInset: topInset,
            bottomInset: bottomInset,
            toolbarHeight: Self.toolbarHeight
        )
        let activePosition = CaptionPositionMath.position(forCenter: currentCenter, stageSize: stageSize)
        let isPressing = longPressPhase == .pressing
        let bubbleScale: CGFloat = isDragging ? 1.03 : (isPressing ? 0.97 : 1.0)

        ZStack {
            if isFocused {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        blurAndCommit()
                    }
            }

            if isDragging && snappedCenterX {
                Path { path in
                    path.move(to: CGPoint(x: currentCenter.x, y: max(0, topInset)))
                    path.addLine(to: CGPoint(x: currentCenter.x, y: stageH - max(0, bottomInset)))
                }
                .stroke(brandColor.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            VideoCaptionBubble(
                playbackTime: playbackTime,
                sentences: sentences,
                showBilingual: showBilingual,
                fallbackText: sentences.first?.text ?? copy.captionPlaceholder,
                fallbackSecondaryText: sentences.first?.secondaryText,
                fontSize: CaptionFontScale.fontSize(scale: fontScale, isRegularWidth: isRegularWidth),
                maxWidth: maxBubbleWidth,
                isFocused: isFocused,
                isPressing: isPressing,
                isDragging: isDragging,
                isNearTop: chrome.isNearTop,
                toolbarFlushRight: chrome.toolbarFlushRight,
                brandColor: brandColor
            )
            .scaleEffect(bubbleScale)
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
                including: (isFocused && longPressPhase == .idle) ? .all : .none
            )
            .simultaneousGesture(
                longPressActivateAndDragGesture(baseCenter: baseCenter),
                including: (!isFocused || longPressPhase != .idle) ? .all : .none
            )
            .position(x: currentCenter.x, y: currentCenter.y)
            .animation(isDragging ? nil : .easeOut(duration: 0.16), value: currentCenter)
            .animation(.easeOut(duration: 0.14), value: bubbleScale)

            if isFocused {
                if isDragging {
                    activeCoordPill(for: activePosition)
                        .position(x: chrome.coordCenter.x, y: chrome.coordCenter.y)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                } else {
                    idleDragHintPill
                        .position(x: chrome.hintCenter.x, y: chrome.hintCenter.y)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                VideoCaptionToolbar(
                    fontScale: fontScale,
                    width: chrome.toolbarWidth,
                    height: Self.toolbarHeight,
                    isNearTop: chrome.isNearTop,
                    isFlush: chrome.toolbarFlushRight,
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
                .position(x: chrome.toolbarCenter.x, y: chrome.toolbarCenter.y)
                .opacity(isDragging ? 0 : 1)
                .allowsHitTesting(!isDragging)
            }
        }
        .frame(width: stageW, height: stageH)
        .coordinateSpace(name: Self.stageCoordinateSpace)
        .animation(.easeOut(duration: 0.16), value: isFocused)
        .animation(.easeOut(duration: 0.12), value: isDragging)
        .animation(.easeOut(duration: 0.12), value: snappedCenterX)
        .onChange(of: longPressPhase) { oldPhase, newPhase in
            if oldPhase == .active && newPhase == .idle && dragCenter != nil {
                if let dragCenter {
                    commitDrop(dragCenter)
                }
            }
        }
    }

    private func focusedDragGesture(baseCenter: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.stageCoordinateSpace))
            .onChanged { value in
                if dragStartCenter == nil {
                    dragStartCenter = baseCenter
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                let start = dragStartCenter ?? baseCenter
                applyDrag(CGPoint(
                    x: start.x + value.translation.width,
                    y: start.y + value.translation.height
                ))
            }
            .onEnded { value in
                let start = dragStartCenter ?? baseCenter
                let dropped = snapped(CGPoint(
                    x: start.x + value.translation.width,
                    y: start.y + value.translation.height
                ))
                commitDrop(dropped.center)
            }
    }

    private func longPressActivateAndDragGesture(baseCenter: CGPoint) -> some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.stageCoordinateSpace)))
            .updating($longPressPhase) { value, state, _ in
                switch value {
                case .first(true):
                    state = .pressing
                case .second(true, _):
                    state = .active
                default:
                    state = .idle
                }
            }
            .onChanged { value in
                switch value {
                case .first:
                    break
                case .second(true, let drag):
                    if !isFocused {
                        isFocused = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                    if dragStartCenter == nil {
                        dragStartCenter = baseCenter
                        dragCenter = baseCenter
                    }
                    if let drag {
                        let start = dragStartCenter ?? baseCenter
                        applyDrag(CGPoint(
                            x: start.x + drag.translation.width,
                            y: start.y + drag.translation.height
                        ))
                    }
                case .second(false, _):
                    break
                }
            }
            .onEnded { value in
                if case .second(true, let drag) = value, let drag, dragStartCenter != nil {
                    let start = dragStartCenter ?? baseCenter
                    let dropped = snapped(CGPoint(
                        x: start.x + drag.translation.width,
                        y: start.y + drag.translation.height
                    ))
                    commitDrop(dropped.center)
                } else {
                    dragStartCenter = nil
                    dragCenter = nil
                    snappedCenterX = false
                }
            }
    }

    private func commitDrop(_ dropped: CGPoint) {
        let next = CaptionPositionMath.position(forCenter: dropped, stageSize: stageSize)
        position = next
        CaptionPositionMath.savePosition(next, for: surface)
        dragStartCenter = nil
        dragCenter = nil
        snappedCenterX = false
    }

    private func blurAndCommit() {
        if let dragCenter {
            commitDrop(dragCenter)
        }
        snappedCenterX = false
        isFocused = false
    }

    private var idleDragHintPill: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 10, weight: .semibold))
            Text(copy.holdToDrag)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
        }
        .foregroundStyle(.white.opacity(0.86))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.black.opacity(0.72), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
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
    let showBilingual: Bool
    let fallbackText: String
    let fallbackSecondaryText: String?
    let fontSize: CGFloat
    let maxWidth: CGFloat
    let isFocused: Bool
    let isPressing: Bool
    let isDragging: Bool
    let isNearTop: Bool
    let toolbarFlushRight: Bool
    let brandColor: Color

    @State private var lastNonEmptyPrimary: String?
    @State private var lastNonEmptySecondary: String?

    var body: some View {
        let active = CaptionPlayback.activeSubtitle(in: sentences, at: playbackTime.currentTimeSec)
        let displayPrimary = active?.primary ?? (isFocused ? (lastNonEmptyPrimary ?? fallbackText) : nil)
        let rawSecondary = active != nil
            ? active?.secondary
            : (isFocused ? (lastNonEmptySecondary ?? fallbackSecondaryText) : nil)
        let displaySecondary = showBilingual ? rawSecondary : nil
        let secondaryFontSize = max(11, (fontSize * 0.8).rounded())
        let shape = bubbleShape
        let transitionKey = "\(displayPrimary ?? "")|\(displaySecondary ?? "")"

        Group {
            if let displayPrimary {
                MaxWidthFittingLayout(maxWidth: maxWidth) {
                    VStack(spacing: 4) {
                        Text(displayPrimary)
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)

                        if let displaySecondary, !displaySecondary.isEmpty {
                            Text(displaySecondary)
                                .font(.system(size: secondaryFontSize, weight: .regular))
                                .foregroundStyle(.white.opacity(0.76))
                                .multilineTextAlignment(.center)
                                .lineSpacing(2)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .background(shape.fill(.black.opacity(0.68)))
                .overlay {
                    if isFocused {
                        shape
                            .stroke(brandColor.opacity(0.92), lineWidth: 1.5)
                            .shadow(color: brandColor.opacity(0.35), radius: 4)
                    } else if isPressing {
                        shape
                            .stroke(brandColor.opacity(0.55), lineWidth: 1.25)
                    }
                }
                .shadow(
                    color: .black.opacity(isDragging ? 0.55 : 0.35),
                    radius: isDragging ? 10 : 4,
                    y: isDragging ? 5 : 1
                )
                .contentShape(shape)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.14), value: transitionKey)
        .onChange(of: active?.primary, initial: true) { _, next in
            if let next, !next.isEmpty {
                lastNonEmptyPrimary = next
                lastNonEmptySecondary = active?.secondary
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

/// Caps proposed width at `maxWidth` while returning the child's tight fitted size instead of expanding.
private struct MaxWidthFittingLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let cappedWidth = proposal.width.map { min($0, maxWidth) } ?? maxWidth
        return subview.sizeThatFits(ProposedViewSize(width: cappedWidth, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        subview.place(
            at: CGPoint(x: bounds.midX, y: bounds.midY),
            anchor: .center,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}
