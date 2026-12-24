import AppKit
import CoreImage
import SwiftUI

/// Real-time GPU-accelerated CoreImage `CIPixellate` mosaic backdrop over `AVPlayerLayer`.
/// Uses `CALayer.backgroundFilters` so live video frames underneath are pixelated at 60fps.
private struct MosaicBackdropNSView: NSViewRepresentable {
    let intensity: Double

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layerUsesCoreImageFilters = true
        view.layer?.masksToBounds = true
        view.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
        applyFilter(to: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        applyFilter(to: nsView)
    }

    private func applyFilter(to view: NSView) {
        let clamped = max(10, min(100, intensity))
        // Map 10..100% intensity -> 6..34pt pixel block size
        let scale = 6.0 + ((clamped - 10.0) / 90.0) * 28.0
        if let filter = CIFilter(name: "CIPixellate") {
            filter.setValue(scale, forKey: kCIInputScaleKey)
            filter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
            view.layer?.backgroundFilters = [filter]
        }
        view.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.12 + (clamped / 100.0) * 0.28).cgColor
    }
}

/// Draggable & 8-handle resizable real-time pixelation mosaic blocker (`desktop/ui/SubtitleBlocker.tsx`).
struct SubtitleBlockerOverlay: View {
    @Binding var rect: SubtitleBlockerRect
    @Binding var intensity: Double
    let onCommit: (SubtitleBlockerRect) -> Void
    let onReset: () -> Void
    let onClose: () -> Void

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
                ZStack {
                    // Subtle frosted material fallback + real-time CoreImage pixelation mosaic
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.ultraThinMaterial.opacity(0.45))

                    MosaicBackdropNSView(intensity: intensity)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isHovered ? EarTheme.brandBlue.opacity(0.92) : Color.white.opacity(0.24),
                            lineWidth: isHovered ? 1.5 : 1
                        )
                )
                .gesture(dragGesture(mode: .move, cw: cw, ch: ch))

                // Floating top control pill on hover (move hint + intensity slider + reset + close)
                if isHovered {
                    HStack(spacing: 8) {
                        EarIcon(.move, size: 11)
                            .foregroundStyle(.white.opacity(0.8))

                        Text(L("player.blocker.intensity"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))

                        Slider(value: $intensity, in: 10...100, step: 5)
                            .controlSize(.mini)
                            .tint(EarTheme.brandBlue)
                            .frame(width: 68)

                        Text("\(Int(intensity))%")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 28, alignment: .trailing)

                        Divider().frame(height: 11).overlay(Color.white.opacity(0.25))

                        Button(action: onReset) {
                            EarIcon(.repeat, size: 11)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .buttonStyle(.plain)
                        .help(L("player.blocker.reset"))

                        Button(action: onClose) {
                            EarIcon(.x, size: 11)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .buttonStyle(.plain)
                        .help(L("action.close"))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.78), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .offset(y: -30)
                }

                // 8-direction resize handles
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
