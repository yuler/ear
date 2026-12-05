// Attached tab toolbar and intensity slider: ios/Ear/Views/Player/SubtitleBlockerToolbar.swift
import AVFoundation
import SwiftUI
import UIKit

struct SubtitleBlockerOverlay: View {
    let player: AVPlayer
    let committedRect: SubtitleBlockerRect
    @Binding var isFocused: Bool
    @Binding var intensity: Double
    /// Top bleed of the full-bleed visual stage relative to this overlay's frame.
    /// Mosaic mapping converts blocker coords into the taller aspect-fill video layer.
    let overlayTopInset: CGFloat
    let brandColor: Color
    let copy: AppCopy
    let onCommitRect: (SubtitleBlockerRect) -> Void
    let onCommitIntensity: (Double) -> Void
    let onReset: () -> Void
    let onClose: () -> Void

    @State private var draftRect: SubtitleBlockerRect
    @State private var dragStartRect: SubtitleBlockerRect?
    @State private var activeHandle: SubtitleBlockerDragMath.Handle?

    private static let stageCoordinateSpace = "subtitleBlockerStage"
    private static let toolbarHeight: CGFloat = 30
    private static let nearTopThreshold: CGFloat = 42
    private static let sideHandleMinHeight: CGFloat = 48
    private static let centerHintMinHeight: CGFloat = 40

    init(
        player: AVPlayer,
        committedRect: SubtitleBlockerRect,
        isFocused: Binding<Bool>,
        intensity: Binding<Double>,
        overlayTopInset: CGFloat = 0,
        brandColor: Color,
        copy: AppCopy,
        onCommitRect: @escaping (SubtitleBlockerRect) -> Void,
        onCommitIntensity: @escaping (Double) -> Void,
        onReset: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.player = player
        self.committedRect = committedRect
        self._isFocused = isFocused
        self._intensity = intensity
        self.overlayTopInset = overlayTopInset
        self.brandColor = brandColor
        self.copy = copy
        self.onCommitRect = onCommitRect
        self.onCommitIntensity = onCommitIntensity
        self.onReset = onReset
        self.onClose = onClose
        self._draftRect = State(initialValue: committedRect)
    }

    private var isInteracting: Bool { activeHandle != nil }

    var body: some View {
        GeometryReader { geo in
            let stageW = max(1, geo.size.width)
            let stageH = max(1, geo.size.height)

            let boxW = max(36, stageW * CGFloat(draftRect.width / 100.0))
            let boxH = max(22, stageH * CGFloat(draftRect.height / 100.0))
            let boxLeft = stageW * CGFloat(draftRect.x / 100.0)
            let boxTop = stageH * CGFloat(draftRect.y / 100.0)
            let boxRight = boxLeft + boxW
            let boxBottom = boxTop + boxH
            let boxCenterX = boxLeft + boxW / 2.0
            let boxCenterY = boxTop + boxH / 2.0

            let isNearTop = boxTop < Self.nearTopThreshold
            let showSideEdgeHandles = boxH >= Self.sideHandleMinHeight
            let toolbarW = min(224, max(172, stageW - 8))
            let toolbarLeft = min(max(4, boxRight - toolbarW), max(4, stageW - toolbarW - 4))
            let toolbarCenterX = toolbarLeft + toolbarW / 2.0
            let toolbarCenterY: CGFloat = isNearTop
                ? min(stageH - Self.toolbarHeight / 2.0 - 2, boxBottom + Self.toolbarHeight / 2.0 - 0.5)
                : max(Self.toolbarHeight / 2.0 + 2, boxTop - Self.toolbarHeight / 2.0 + 0.5)

            let toolbarFlushRight = abs((toolbarLeft + toolbarW) - boxRight) < 6

            ZStack {
                if isFocused {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            blurAndCommit()
                        }
                }

                blockerSurface(
                    boxW: boxW,
                    boxH: boxH,
                    isNearTop: isNearTop,
                    toolbarFlushRight: toolbarFlushRight,
                    stageSize: geo.size
                )
                .position(x: boxCenterX, y: boxCenterY)

                if isFocused {
                    if !isInteracting && boxH >= Self.centerHintMinHeight {
                        idleHintPill
                            .position(x: boxCenterX, y: boxCenterY)
                            .allowsHitTesting(false)
                    }

                    if isInteracting {
                        let pillY: CGFloat = isNearTop
                            ? min(stageH - 18, boxBottom + 18)
                            : max(18, boxTop - 18)
                        let pillX = min(max(64, boxCenterX), max(64, stageW - 64))
                        activeCoordPill
                            .position(x: pillX, y: pillY)
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }

                    resizeHandlesLayer(
                        boxLeft: boxLeft,
                        boxTop: boxTop,
                        boxW: boxW,
                        boxH: boxH,
                        isNearTop: isNearTop,
                        showSideEdgeHandles: showSideEdgeHandles,
                        toolbarFlushRight: toolbarFlushRight,
                        stageSize: geo.size
                    )
                    .allowsHitTesting(isFocused)

                    SubtitleBlockerToolbar(
                        intensity: $intensity,
                        width: toolbarW,
                        height: Self.toolbarHeight,
                        isNearTop: isNearTop,
                        brandColor: brandColor,
                        copy: copy,
                        onCommitIntensity: onCommitIntensity,
                        onReset: {
                            draftRect = .defaultRect
                            intensity = SubtitleBlockerIntensity.defaultValue
                            onReset()
                        },
                        onClose: {
                            isFocused = false
                            onClose()
                        }
                    )
                    .position(x: toolbarCenterX, y: toolbarCenterY)
                    .opacity(isInteracting ? 0 : 1)
                    .allowsHitTesting(!isInteracting)
                }
            }
            .coordinateSpace(name: Self.stageCoordinateSpace)
            .animation(.easeOut(duration: 0.16), value: isFocused)
            .animation(.easeOut(duration: 0.12), value: isInteracting)
        }
        .onChange(of: committedRect) { _, updated in
            if activeHandle == nil {
                draftRect = updated
            }
        }
    }

    @ViewBuilder
    private func blockerSurface(
        boxW: CGFloat,
        boxH: CGFloat,
        isNearTop: Bool,
        toolbarFlushRight: Bool,
        stageSize: CGSize
    ) -> some View {
        let shape = blockerShape(isNearTop: isNearTop, toolbarFlushRight: toolbarFlushRight)

        ZStack {
            VideoMosaicSurfaceView(
                player: player,
                blockerRect: draftRect,
                containerSize: stageSize,
                intensity: intensity,
                overlayTopInset: overlayTopInset
            )
            .clipShape(shape)

            if isFocused {
                shape
                    .stroke(brandColor.opacity(0.92), lineWidth: 1.5)
                    .shadow(color: brandColor.opacity(0.35), radius: 4)
            }
        }
        .frame(width: boxW, height: boxH)
        .contentShape(shape)
        .onTapGesture {
            if !isFocused {
                isFocused = true
                UISelectionFeedbackGenerator().selectionChanged()
            }
        }
        .gesture(
            dragGesture(handle: .move, container: stageSize),
            including: isFocused ? .all : .none
        )
    }

    private func blockerShape(isNearTop: Bool, toolbarFlushRight: Bool) -> UnevenRoundedRectangle {
        let r: CGFloat = 8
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

    @ViewBuilder
    private func resizeHandlesLayer(
        boxLeft: CGFloat,
        boxTop: CGFloat,
        boxW: CGFloat,
        boxH: CGFloat,
        isNearTop: Bool,
        showSideEdgeHandles: Bool,
        toolbarFlushRight: Bool,
        stageSize: CGSize
    ) -> some View {
        let boxRight = boxLeft + boxW
        let boxBottom = boxTop + boxH
        let midX = boxLeft + boxW / 2.0
        let midY = boxTop + boxH / 2.0
        let hPillW = min(44, max(20, boxW * 0.22))
        let vPillH = min(36, max(16, boxH * 0.35))

        // Top & bottom edge pills
        edgeHandle(
            horizontal: true,
            pillLength: hPillW,
            active: activeHandle == .resizeTop
        )
        .position(x: midX, y: boxTop)
        .gesture(dragGesture(handle: .resizeTop, container: stageSize))

        edgeHandle(
            horizontal: true,
            pillLength: hPillW,
            active: activeHandle == .resizeBottom
        )
        .position(x: midX, y: boxBottom)
        .gesture(dragGesture(handle: .resizeBottom, container: stageSize))

        // Left & right edge pills (hidden when box is short to avoid colliding with corner dots)
        if showSideEdgeHandles {
            edgeHandle(
                horizontal: false,
                pillLength: vPillH,
                active: activeHandle == .resizeLeft
            )
            .position(x: boxLeft, y: midY)
            .gesture(dragGesture(handle: .resizeLeft, container: stageSize))

            edgeHandle(
                horizontal: false,
                pillLength: vPillH,
                active: activeHandle == .resizeRight
            )
            .position(x: boxRight, y: midY)
            .gesture(dragGesture(handle: .resizeRight, container: stageSize))
        }

        // Corner dots (hide the corner occupied by the flush-attached toolbar)
        cornerHandle(active: activeHandle == .resizeTopLeft)
            .position(x: boxLeft, y: boxTop)
            .gesture(dragGesture(handle: .resizeTopLeft, container: stageSize))

        if isNearTop || !toolbarFlushRight {
            cornerHandle(active: activeHandle == .resizeTopRight)
                .position(x: boxRight, y: boxTop)
                .gesture(dragGesture(handle: .resizeTopRight, container: stageSize))
        }

        cornerHandle(active: activeHandle == .resizeBottomLeft)
            .position(x: boxLeft, y: boxBottom)
            .gesture(dragGesture(handle: .resizeBottomLeft, container: stageSize))

        if !isNearTop || !toolbarFlushRight {
            cornerHandle(active: activeHandle == .resizeBottomRight)
                .position(x: boxRight, y: boxBottom)
                .gesture(dragGesture(handle: .resizeBottomRight, container: stageSize))
        }
    }

    private func edgeHandle(horizontal: Bool, pillLength: CGFloat, active: Bool) -> some View {
        Capsule()
            .fill(brandColor)
            .overlay(Capsule().stroke(Color.black.opacity(0.55), lineWidth: 1))
            .frame(
                width: horizontal ? pillLength : (active ? 6 : 5),
                height: horizontal ? (active ? 6 : 5) : pillLength
            )
            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
            .scaleEffect(active ? 1.12 : 1.0)
            .frame(
                width: horizontal ? max(36, pillLength + 16) : 26,
                height: horizontal ? 26 : max(36, pillLength + 16)
            )
            .contentShape(Rectangle())
    }

    private func cornerHandle(active: Bool) -> some View {
        Circle()
            .fill(brandColor)
            .overlay(Circle().stroke(Color.black.opacity(0.55), lineWidth: 1))
            .frame(width: active ? 14 : 12, height: active ? 14 : 12)
            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
    }

    private var idleHintPill: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 10, weight: .semibold))
            Text(copy.holdToDrag)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
        }
        .foregroundStyle(.white.opacity(0.8))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.black.opacity(0.48), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75))
    }

    private var activeCoordPill: some View {
        let label: String = {
            if activeHandle == .move {
                return "\(Int(draftRect.x.rounded()))%, \(Int(draftRect.y.rounded()))%"
            }
            return "\(Int(draftRect.width.rounded()))% × \(Int(draftRect.height.rounded()))%"
        }()

        return HStack(spacing: 5) {
            Image(systemName: activeHandle == .move
                  ? "arrow.up.and.down.and.arrow.left.and.right"
                  : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 10, weight: .semibold))
            Text(label)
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

    private func dragGesture(handle: SubtitleBlockerDragMath.Handle, container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.stageCoordinateSpace))
            .onChanged { value in
                if dragStartRect == nil {
                    dragStartRect = draftRect
                    activeHandle = handle
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                let start = dragStartRect ?? draftRect
                draftRect = SubtitleBlockerDragMath.updatedRect(
                    from: start,
                    translation: value.translation,
                    containerSize: container,
                    handle: handle
                )
            }
            .onEnded { value in
                let start = dragStartRect ?? draftRect
                let finalRect = SubtitleBlockerDragMath.updatedRect(
                    from: start,
                    translation: value.translation,
                    containerSize: container,
                    handle: handle
                )
                draftRect = finalRect
                dragStartRect = nil
                activeHandle = nil
                onCommitRect(finalRect)
            }
    }

    private func blurAndCommit() {
        if draftRect != committedRect {
            onCommitRect(draftRect)
        }
        activeHandle = nil
        dragStartRect = nil
        isFocused = false
    }
}
