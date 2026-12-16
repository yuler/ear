import SwiftUI

/// Draggable and resizable frosted blur overlay to conceal hardcoded subtitles on video.
struct SubtitleBlockerOverlay: View {
    @Binding var rect: SubtitleBlockerRect
    let onCommit: (SubtitleBlockerRect) -> Void
    let onReset: () -> Void

    @State private var dragStartRect: SubtitleBlockerRect?
    @State private var isHovered = false

    var body: some View {
        GeometryReader { geo in
            let cw = max(1, geo.size.width)
            let ch = max(1, geo.size.height)
            let frameX = (rect.x / 100.0) * cw
            let frameY = (rect.y / 100.0) * ch
            let frameW = max(24, (rect.width / 100.0) * cw)
            let frameH = max(16, (rect.height / 100.0) * ch)

            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.black.opacity(0.68))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(
                                isHovered ? EarTheme.brandBlue.opacity(0.9) : Color.white.opacity(0.22),
                                lineWidth: isHovered ? 1.5 : 1
                            )
                    )
                    .gesture(dragGesture(mode: .move, cw: cw, ch: ch))

                if isHovered {
                    HStack(spacing: 6) {
                        Image(systemName: "hand.draw")
                            .font(.caption2)
                        Text(String(localized: "player.blocker.drag_hint"))
                            .font(.caption2.weight(.medium))
                        Button(action: onReset) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "player.blocker.reset"))
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.55), in: Capsule())
                }

                // Corner resize handles
                resizeHandle(mode: .nw, cw: cw, ch: ch, alignment: .topLeading)
                resizeHandle(mode: .ne, cw: cw, ch: ch, alignment: .topTrailing)
                resizeHandle(mode: .sw, cw: cw, ch: ch, alignment: .bottomLeading)
                resizeHandle(mode: .se, cw: cw, ch: ch, alignment: .bottomTrailing)
                resizeHandle(mode: .n, cw: cw, ch: ch, alignment: .top)
                resizeHandle(mode: .s, cw: cw, ch: ch, alignment: .bottom)
                resizeHandle(mode: .w, cw: cw, ch: ch, alignment: .leading)
                resizeHandle(mode: .e, cw: cw, ch: ch, alignment: .trailing)
            }
            .frame(width: frameW, height: frameH)
            .position(x: frameX + frameW / 2, y: frameY + frameH / 2)
            .onHover { hovering in
                isHovered = hovering
            }
        }
    }

    private func resizeHandle(
        mode: BlockerDragMode,
        cw: CGFloat,
        ch: CGFloat,
        alignment: Alignment
    ) -> some View {
        let isCorner = [.nw, .ne, .sw, .se].contains(mode)
        return Color.clear
            .frame(width: isCorner ? 14 : 10, height: isCorner ? 14 : 10)
            .contentShape(Rectangle())
            .overlay(
                Group {
                    if isHovered && isCorner {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 7, height: 7)
                            .shadow(radius: 1)
                    }
                }
            )
            .gesture(dragGesture(mode: mode, cw: cw, ch: ch))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }

    private func dragGesture(mode: BlockerDragMode, cw: CGFloat, ch: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("blockerStage"))
            .onChanged { value in
                let base = dragStartRect ?? rect
                if dragStartRect == nil {
                    dragStartRect = base
                }
                rect = SubtitleBlockerMath.computeDeltaRect(
                    mode: mode,
                    initial: base,
                    dxPoints: value.translation.width,
                    dyPoints: value.translation.height,
                    containerWidth: cw,
                    containerHeight: ch
                )
            }
            .onEnded { _ in
                let finalRect = SubtitleBlockerMath.clamped(rect)
                rect = finalRect
                dragStartRect = nil
                onCommit(finalRect)
            }
    }
}
