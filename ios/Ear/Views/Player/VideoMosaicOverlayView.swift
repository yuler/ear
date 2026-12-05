import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import SwiftUI
import UIKit

/// Real-time GPU-pixelated video mosaic surface for the inline subtitle blocker.
/// Samples live `AVPlayer` frames via `AVPlayerItemVideoOutput`, crops only the
/// covered region, and runs Core Image pre-blur + `CIPixellate` to match desktop's
/// area-averaged mosaic shader. Updates live during playback and while dragging
/// even when the video is paused.
struct VideoMosaicSurfaceView: UIViewRepresentable {
    let player: AVPlayer
    let blockerRect: SubtitleBlockerRect
    let containerSize: CGSize
    var intensity: Double = VideoMosaicMath.defaultIntensity
    var overlayTopInset: CGFloat = 0

    func makeUIView(context: Context) -> MosaicCanvasUIView {
        let view = MosaicCanvasUIView()
        view.configure(
            player: player,
            blockerRect: blockerRect,
            containerSize: containerSize,
            intensity: intensity,
            overlayTopInset: overlayTopInset
        )
        return view
    }

    func updateUIView(_ uiView: MosaicCanvasUIView, context: Context) {
        uiView.configure(
            player: player,
            blockerRect: blockerRect,
            containerSize: containerSize,
            intensity: intensity,
            overlayTopInset: overlayTopInset
        )
    }

    static func dismantleUIView(_ uiView: MosaicCanvasUIView, coordinator: ()) {
        uiView.teardown()
    }
}

final class MosaicCanvasUIView: UIView {
    private static let sharedCIContext = CIContext(options: [
        .useSoftwareRenderer: false,
        .cacheIntermediates: false,
    ])

    private let mosaicLayer = CALayer()
    private var displayLink: CADisplayLink?
    private var itemObservation: NSKeyValueObservation?
    private weak var observedPlayer: AVPlayer?
    private weak var attachedItem: AVPlayerItem?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var orientationTask: Task<Void, Never>?

    private var blockerRect: SubtitleBlockerRect = .defaultRect
    private var containerSize: CGSize = .zero
    private var intensity: Double = VideoMosaicMath.defaultIntensity
    private var overlayTopInset: CGFloat = 0
    private var videoOrientation: CGImagePropertyOrientation = .up
    private var lastPixelBuffer: CVPixelBuffer?
    private var needsRerender = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0.12, alpha: 0.85)
        clipsToBounds = true
        mosaicLayer.contentsGravity = .resize
        mosaicLayer.masksToBounds = true
        layer.addSublayer(mosaicLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        displayLink?.invalidate()
        orientationTask?.cancel()
        itemObservation?.invalidate()
        if let item = attachedItem, let output = videoOutput {
            item.remove(output)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            startDisplayLink()
            needsRerender = true
            renderCurrentFrameIfNeeded()
        } else {
            stopDisplayLink()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        needsRerender = true
        renderCurrentFrameIfNeeded()
    }

    func configure(
        player: AVPlayer,
        blockerRect: SubtitleBlockerRect,
        containerSize: CGSize,
        intensity: Double,
        overlayTopInset: CGFloat = 0
    ) {
        let geometryChanged =
            self.blockerRect != blockerRect ||
            self.containerSize != containerSize ||
            self.intensity != intensity ||
            self.overlayTopInset != overlayTopInset

        self.blockerRect = blockerRect
        self.containerSize = containerSize
        self.intensity = intensity
        self.overlayTopInset = overlayTopInset

        if observedPlayer !== player {
            attachPlayer(player)
        } else if attachedItem !== player.currentItem {
            attachItem(player.currentItem)
        }

        if geometryChanged {
            needsRerender = true
            renderCurrentFrameIfNeeded()
        }
    }

    func teardown() {
        stopDisplayLink()
        orientationTask?.cancel()
        orientationTask = nil
        itemObservation?.invalidate()
        itemObservation = nil
        detachCurrentItem()
        observedPlayer = nil
        lastPixelBuffer = nil
    }

    private func attachPlayer(_ player: AVPlayer) {
        itemObservation?.invalidate()
        detachCurrentItem()
        observedPlayer = player
        itemObservation = player.observe(\.currentItem, options: [.initial, .new]) { [weak self] observed, _ in
            let current = observed.currentItem
            DispatchQueue.main.async { [weak self] in
                self?.attachItem(current)
            }
        }
    }

    private func attachItem(_ item: AVPlayerItem?) {
        guard attachedItem !== item else { return }
        detachCurrentItem()
        attachedItem = item
        lastPixelBuffer = nil
        videoOrientation = .up
        mosaicLayer.contents = nil

        guard let item else { return }

        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
        ]
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
        output.suppressesPlayerRendering = false
        item.add(output)
        videoOutput = output
        needsRerender = true

        orientationTask?.cancel()
        let asset = item.asset
        orientationTask = Task { [weak self] in
            let orientation = await Self.resolveOrientation(for: asset)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.attachedItem === item else { return }
                if self.videoOrientation != orientation {
                    self.videoOrientation = orientation
                    self.needsRerender = true
                    self.renderCurrentFrameIfNeeded()
                }
            }
        }
    }

    private func detachCurrentItem() {
        orientationTask?.cancel()
        orientationTask = nil
        if let item = attachedItem, let output = videoOutput {
            item.remove(output)
        }
        attachedItem = nil
        videoOutput = nil
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let proxy = DisplayLinkProxy { [weak self] in
            self?.renderCurrentFrameIfNeeded()
        }
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    private func renderCurrentFrameIfNeeded() {
        guard bounds.width > 0, bounds.height > 0 else { return }

        var hasFreshFrame = false
        if let output = videoOutput {
            let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
            if itemTime.isValid, output.hasNewPixelBuffer(forItemTime: itemTime),
               let buffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
                lastPixelBuffer = buffer
                hasFreshFrame = true
            } else if lastPixelBuffer == nil,
                      let currentTime = observedPlayer?.currentTime(),
                      currentTime.isValid,
                      let buffer = output.copyPixelBuffer(forItemTime: currentTime, itemTimeForDisplay: nil) {
                lastPixelBuffer = buffer
                hasFreshFrame = true
            }
        }

        guard hasFreshFrame || needsRerender else { return }
        needsRerender = false

        guard let pixelBuffer = lastPixelBuffer else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mosaicLayer.contents = nil
            CATransaction.commit()
            return
        }

        var source = CIImage(cvPixelBuffer: pixelBuffer)
        if videoOrientation != .up {
            source = source.oriented(videoOrientation)
        }

        guard let mapping = VideoMosaicMath.cropMapping(
            blockerRect: blockerRect,
            containerSize: containerSize,
            videoExtent: source.extent,
            intensity: intensity,
            overlayTopInset: overlayTopInset
        ) else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mosaicLayer.contents = nil
            CATransaction.commit()
            return
        }

        // Crop a slightly padded strip around the blocker so Core Image only filters
        // the covered area rather than the entire video frame.
        let pad = mapping.pixelScale * 1.5
        let paddedRect = mapping.ciCropRect
            .insetBy(dx: -pad, dy: -pad)
            .intersection(source.extent)
        let cropped = source.cropped(to: paddedRect).clampedToExtent()

        let blur = CIFilter.gaussianBlur()
        blur.inputImage = cropped
        blur.radius = Float(max(1.0, mapping.pixelScale * 0.25))

        let pixellate = CIFilter.pixellate()
        pixellate.inputImage = blur.outputImage ?? cropped
        pixellate.scale = Float(mapping.pixelScale)
        pixellate.center = CGPoint(x: source.extent.midX, y: source.extent.midY)

        guard let filtered = pixellate.outputImage?.cropped(to: mapping.ciCropRect),
              let cgImage = Self.sharedCIContext.createCGImage(filtered, from: mapping.ciCropRect) else {
            return
        }

        let norm = mapping.normalizedOverlayFrame
        let targetFrame = CGRect(
            x: norm.minX * bounds.width,
            y: norm.minY * bounds.height,
            width: norm.width * bounds.width,
            height: norm.height * bounds.height
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mosaicLayer.frame = targetFrame
        mosaicLayer.contents = cgImage
        CATransaction.commit()
    }

    private static func resolveOrientation(for asset: AVAsset) async -> CGImagePropertyOrientation {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let t = try? await track.load(.preferredTransform) else {
            return .up
        }
        let isPortraitRight = abs(t.a) < 0.01 && abs(t.d) < 0.01 && t.b > 0.5 && t.c < -0.5
        if isPortraitRight { return .right }
        let isPortraitLeft = abs(t.a) < 0.01 && abs(t.d) < 0.01 && t.b < -0.5 && t.c > 0.5
        if isPortraitLeft { return .left }
        let isUpsideDown = t.a < -0.5 && t.d < -0.5 && abs(t.b) < 0.01 && abs(t.c) < 0.01
        if isUpsideDown { return .down }
        return .up
    }
}

private final class DisplayLinkProxy: NSObject {
    private let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func tick() {
        handler()
    }
}
