import CoreGraphics
import Foundation

public struct SpokenWordProgress: Equatable, Sendable {
    /// Normalized progress within the sentence speech window (0...1).
    public let progress: Double
    /// Currently spoken word index: -1 before speech starts, tokens.count after speech ends.
    public let spokenIndex: Int

    public init(progress: Double, spokenIndex: Int) {
        self.progress = progress
        self.spokenIndex = spokenIndex
    }
}

public enum SubtitleStudioHelpers {
    private static let leadingOpeningPunct = Set("「『（([{\"'“‘")
    private static let trailingClosingPunct = Set("，。！？；：、.,!?;:」』）)]}\"'”’—…")

    /// Normalize a word token for star/selection lookup (lowercased, stripped surrounding punctuation).
    public static func normalizeWordToken(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'"))
        let scalars = Array(raw.unicodeScalars)
        var start = 0
        var end = scalars.count
        while start < end && !allowed.contains(scalars[start]) {
            start += 1
        }
        while end > start && !allowed.contains(scalars[end - 1]) {
            end -= 1
        }
        guard start < end else { return "" }
        return String(String.UnicodeScalarView(scalars[start..<end])).lowercased()
    }

    /// Split a sentence into clickable display tokens (handles English whitespace & CJK character grouping).
    public static func splitSentenceTokens(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let chunks = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        var tokens: [String] = []

        for chunk in chunks {
            if !CaptionSegmentation.isCJK(chunk) {
                tokens.append(chunk)
                continue
            }
            var pendingPrefix = ""
            var latinBuf = ""

            func flushLatin() {
                if !latinBuf.isEmpty {
                    tokens.append(pendingPrefix + latinBuf)
                    pendingPrefix = ""
                    latinBuf = ""
                }
            }

            for ch in chunk {
                if isCJKScalarCharacter(ch) {
                    flushLatin()
                    tokens.append(pendingPrefix + String(ch))
                    pendingPrefix = ""
                } else if trailingClosingPunct.contains(ch) {
                    flushLatin()
                    if !tokens.isEmpty {
                        tokens[tokens.count - 1].append(ch)
                    } else {
                        pendingPrefix.append(ch)
                    }
                } else if leadingOpeningPunct.contains(ch) {
                    flushLatin()
                    pendingPrefix.append(ch)
                } else {
                    latinBuf.append(ch)
                }
            }
            flushLatin()
            if !pendingPrefix.isEmpty {
                if !tokens.isEmpty {
                    tokens[tokens.count - 1].append(pendingPrefix)
                } else {
                    tokens.append(pendingPrefix)
                }
            }
        }
        return tokens
    }

    /// Estimate which word is currently being spoken within a sentence using
    /// character-weighted timing (longer words receive proportionally more time).
    public static func computeSpokenWordProgress(
        sentence: Sentence,
        currentTimeSec: Double,
        tokens: [String]
    ) -> SpokenWordProgress {
        guard !tokens.isEmpty else {
            return SpokenWordProgress(progress: 0, spokenIndex: -1)
        }
        let span = max(100, sentence.endMs - sentence.startMs)
        let pad = min(150, Int(floor(Double(span) * 0.15)))
        let speechStart = Double(sentence.startMs + pad)
        let speechEnd = max(speechStart + 100.0, Double(sentence.endMs - pad))
        let nowMs = currentTimeSec * 1000.0

        if nowMs < speechStart {
            return SpokenWordProgress(progress: 0, spokenIndex: -1)
        }
        if nowMs >= speechEnd {
            return SpokenWordProgress(progress: 1, spokenIndex: tokens.count)
        }

        let progress = (nowMs - speechStart) / (speechEnd - speechStart)
        let weights = tokens.map { max(2, normalizeWordToken($0).count) }
        let totalWeight = weights.reduce(0, +)
        let target = progress * Double(totalWeight)

        var acc = 0
        for (idx, weight) in weights.enumerated() {
            acc += weight
            if target <= Double(acc) {
                return SpokenWordProgress(progress: progress, spokenIndex: idx)
            }
        }
        return SpokenWordProgress(progress: progress, spokenIndex: tokens.count - 1)
    }

    private static func isCJKScalarCharacter(_ ch: Character) -> Bool {
        ch.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x3040...0x30FF).contains(v) ||
                   (0x3400...0x4DBF).contains(v) ||
                   (0x4E00...0x9FFF).contains(v)
        }
    }
}

public enum SubtitleBlockerIntensity {
    public static let defaultValue: Double = 80
    public static let minValue: Double = 10
    public static let maxValue: Double = 100
    public static let storageKey = "ear.blockerIntensity"

    public static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return defaultValue }
        return min(maxValue, max(minValue, value.rounded()))
    }

    public static func load(from defaults: UserDefaults = .standard) -> Double {
        guard defaults.object(forKey: storageKey) != nil else { return defaultValue }
        return clamp(defaults.double(forKey: storageKey))
    }

    @discardableResult
    public static func save(_ value: Double, to defaults: UserDefaults = .standard) -> Double {
        let clamped = clamp(value)
        defaults.set(clamped, forKey: storageKey)
        return clamped
    }

    /// Normalized 0...1 progress across the 10%...100% intensity range.
    public static func normalizedProgress(for intensity: Double) -> Double {
        (clamp(intensity) - minValue) / (maxValue - minValue)
    }

    /// Opacity for the native material blur layer (0.45...1.0).
    public static func materialOpacity(for intensity: Double) -> Double {
        0.45 + 0.55 * normalizedProgress(for: intensity)
    }

    /// Opacity for the dark tint layer over the material (0.28...0.82).
    public static func tintOpacity(for intensity: Double) -> Double {
        0.28 + 0.54 * normalizedProgress(for: intensity)
    }
}

public enum SubtitleBlockerDragMath {
    public enum Handle: Equatable, Sendable {
        case move
        case resizeTop
        case resizeBottom
        case resizeLeft
        case resizeRight
        case resizeTopLeft
        case resizeTopRight
        case resizeBottomLeft
        case resizeBottomRight

        public var isResize: Bool { self != .move }
    }

    public static func updatedRect(
        from initial: SubtitleBlockerRect,
        translation: CGSize,
        containerSize: CGSize,
        handle: Handle,
        minWidth: Double = 8,
        minHeight: Double = 6
    ) -> SubtitleBlockerRect {
        let base = initial.clamped(minWidth: minWidth, minHeight: minHeight)
        guard containerSize.width > 0, containerSize.height > 0 else {
            return base
        }
        let dxPct = Double(translation.width / containerSize.width) * 100.0
        let dyPct = Double(translation.height / containerSize.height) * 100.0

        if handle == .move {
            let newX = min(100.0 - base.width, max(0.0, base.x + dxPct))
            let newY = min(100.0 - base.height, max(0.0, base.y + dyPct))
            return SubtitleBlockerRect(
                x: newX,
                y: newY,
                width: base.width,
                height: base.height
            ).clamped(minWidth: minWidth, minHeight: minHeight)
        }

        var nx = base.x
        var ny = base.y
        var nw = base.width
        var nh = base.height

        switch handle {
        case .resizeLeft, .resizeTopLeft, .resizeBottomLeft:
            let right = base.x + base.width
            nx = min(right - minWidth, max(0.0, base.x + dxPct))
            nw = right - nx
        case .resizeRight, .resizeTopRight, .resizeBottomRight:
            nw = min(100.0 - base.x, max(minWidth, base.width + dxPct))
        case .move, .resizeTop, .resizeBottom:
            break
        }

        switch handle {
        case .resizeTop, .resizeTopLeft, .resizeTopRight:
            let bottom = base.y + base.height
            ny = min(bottom - minHeight, max(0.0, base.y + dyPct))
            nh = bottom - ny
        case .resizeBottom, .resizeBottomLeft, .resizeBottomRight:
            nh = min(100.0 - base.y, max(minHeight, base.height + dyPct))
        case .move, .resizeLeft, .resizeRight:
            break
        }

        return SubtitleBlockerRect(
            x: nx,
            y: ny,
            width: nw,
            height: nh
        ).clamped(minWidth: minWidth, minHeight: minHeight)
    }
}

public struct WordFlowArrangement: Equatable, Sendable {
    public let size: CGSize
    public let frames: [CGRect]

    public init(size: CGSize, frames: [CGRect]) {
        self.size = size
        self.frames = frames
    }
}

public enum WordFlowLayoutMath {
    /// Arrange word chip sizes into wrapped rows within `maxWidth`.
    /// When `fillProposedWidth` is true and `maxWidth` is finite, the returned size
    /// spans `maxWidth` so SwiftUI never shrinks the layout bounds to `maxRowWidth`
    /// and causes subpixel drift to wrap the last word onto an unallocated row.
    public static func arrange(
        sizes: [CGSize],
        maxWidth: CGFloat,
        horizontalSpacing: CGFloat = 4,
        verticalSpacing: CGFloat = 6,
        fillProposedWidth: Bool = true
    ) -> WordFlowArrangement {
        guard !sizes.isEmpty else {
            let width = (fillProposedWidth && maxWidth.isFinite) ? max(0, maxWidth) : 0
            return WordFlowArrangement(size: CGSize(width: width, height: 0), frames: [])
        }

        let limit = maxWidth.isFinite ? max(0, maxWidth) : CGFloat.infinity
        let epsilon: CGFloat = 0.5
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0
        var frames: [CGRect] = []
        frames.reserveCapacity(sizes.count)

        for rawSize in sizes {
            let itemWidth = limit.isFinite ? min(rawSize.width, limit) : rawSize.width
            let itemSize = CGSize(width: itemWidth, height: rawSize.height)
            if x > 0 && x + itemSize.width > limit + epsilon {
                maxRowWidth = max(maxRowWidth, x - horizontalSpacing)
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: itemSize))
            x += itemSize.width + horizontalSpacing
            rowHeight = max(rowHeight, itemSize.height)
        }

        maxRowWidth = max(maxRowWidth, max(0, x - horizontalSpacing))
        let totalHeight = y + rowHeight
        let finalWidth: CGFloat
        if fillProposedWidth && limit.isFinite {
            finalWidth = limit
        } else {
            finalWidth = limit.isFinite ? min(limit, maxRowWidth) : maxRowWidth
        }
        return WordFlowArrangement(
            size: CGSize(width: finalWidth, height: totalHeight),
            frames: frames
        )
    }
}

public struct VideoMosaicCropMapping: Equatable, Sendable {
    /// Crop rect in Core Image pixel coordinates (bottom-left origin).
    public let ciCropRect: CGRect
    /// Pixelate block size in source video pixels.
    public let pixelScale: CGFloat
    /// Normalized sub-rect inside the blocker view where the video actually appears (top-left origin, 0...1).
    public let normalizedOverlayFrame: CGRect

    public init(ciCropRect: CGRect, pixelScale: CGFloat, normalizedOverlayFrame: CGRect) {
        self.ciCropRect = ciCropRect
        self.pixelScale = pixelScale
        self.normalizedOverlayFrame = normalizedOverlayFrame
    }
}

public enum VideoMosaicMath {
    /// Desktop default blocker intensity (80%) for parity.
    public static let defaultIntensity: Double = 80.0

    /// Compute the aspect-fit display rect of a video inside `containerSize`
    /// (matches `AVPlayerLayer` `.resizeAspect`).
    public static func aspectFitRect(videoSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard videoSize.width > 0, videoSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return .zero
        }
        let scale = min(containerSize.width / videoSize.width, containerSize.height / videoSize.height)
        let w = videoSize.width * scale
        let h = videoSize.height * scale
        return CGRect(
            x: (containerSize.width - w) * 0.5,
            y: (containerSize.height - h) * 0.5,
            width: w,
            height: h
        )
    }

    /// Compute the aspect-fill display rect of a video inside `containerSize`
    /// (matches `AVPlayerLayer` `.resizeAspectFill`). The rect may extend
    /// outside the container on the cropped axis.
    public static func aspectFillRect(videoSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard videoSize.width > 0, videoSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return .zero
        }
        let scale = max(containerSize.width / videoSize.width, containerSize.height / videoSize.height)
        let w = videoSize.width * scale
        let h = videoSize.height * scale
        return CGRect(
            x: (containerSize.width - w) * 0.5,
            y: (containerSize.height - h) * 0.5,
            width: w,
            height: h
        )
    }

    /// Map a percentage-based `SubtitleBlockerRect` in the overlay's `containerSize`
    /// (top-left origin) into the underlying video's Core Image pixel coordinates
    /// (bottom-left origin) and compute the mosaic block scale matching desktop's
    /// 80% intensity.
    ///
    /// The inline player uses `.resizeAspectFill` against the full visual stage
    /// (overlay height + `overlayTopInset` top bleed). Blocker percentages stay in
    /// overlay coordinates; this converts them into the visual stage before cropping.
    public static func cropMapping(
        blockerRect: SubtitleBlockerRect,
        containerSize: CGSize,
        videoExtent: CGRect,
        intensity: Double = defaultIntensity,
        overlayTopInset: CGFloat = 0
    ) -> VideoMosaicCropMapping? {
        let inset = max(0, overlayTopInset)
        let visualSize = CGSize(
            width: containerSize.width,
            height: containerSize.height + inset
        )
        guard visualSize.width > 0, visualSize.height > 0,
              videoExtent.width > 0, videoExtent.height > 0 else {
            return nil
        }

        let blockerFrameInOverlay = CGRect(
            x: containerSize.width * CGFloat(blockerRect.x / 100.0),
            y: containerSize.height * CGFloat(blockerRect.y / 100.0),
            width: max(1, containerSize.width * CGFloat(blockerRect.width / 100.0)),
            height: max(1, containerSize.height * CGFloat(blockerRect.height / 100.0))
        )
        let blockerFrame = CGRect(
            x: blockerFrameInOverlay.minX,
            y: blockerFrameInOverlay.minY + inset,
            width: blockerFrameInOverlay.width,
            height: blockerFrameInOverlay.height
        )

        let displayRect = aspectFillRect(videoSize: videoExtent.size, in: visualSize)
        let visibleDisplay = displayRect.intersection(CGRect(origin: .zero, size: visualSize))
        let intersection = blockerFrame.intersection(visibleDisplay)
        guard !intersection.isNull, intersection.width >= 1, intersection.height >= 1 else {
            return nil
        }

        let relX = (intersection.minX - displayRect.minX) / displayRect.width
        let relYTop = (intersection.minY - displayRect.minY) / displayRect.height
        let relW = intersection.width / displayRect.width
        let relH = intersection.height / displayRect.height

        // Core Image uses bottom-left origin; flip Y relative to videoExtent.
        let ciX = videoExtent.minX + relX * videoExtent.width
        let ciW = max(1, relW * videoExtent.width)
        let ciH = max(1, relH * videoExtent.height)
        let ciY = videoExtent.minY + (1.0 - relYTop - relH) * videoExtent.height
        let ciCrop = CGRect(x: ciX, y: ciY, width: ciW, height: ciH).intersection(videoExtent)
        guard !ciCrop.isNull, ciCrop.width >= 1, ciCrop.height >= 1 else {
            return nil
        }

        // Desktop uses ps = 8 + (intensity/100) * 28 in CSS px (~30.4px at 80% on ~1000px stage,
        // ~12pt on mobile). Scale by source pixels per display point so block size is visually consistent.
        let clampedIntensity = min(100.0, max(10.0, intensity))
        let progress = clampedIntensity / 100.0
        let targetDisplayBlockPt = CGFloat(6.0 + progress * 9.0) // ~13.2pt at 80%
        let videoPixelsPerPoint = videoExtent.width / max(1, displayRect.width)
        let pixelScale = max(4.0, targetDisplayBlockPt * videoPixelsPerPoint)

        let normFrame = CGRect(
            x: (intersection.minX - blockerFrame.minX) / blockerFrame.width,
            y: (intersection.minY - blockerFrame.minY) / blockerFrame.height,
            width: intersection.width / blockerFrame.width,
            height: intersection.height / blockerFrame.height
        )

        return VideoMosaicCropMapping(
            ciCropRect: ciCrop,
            pixelScale: pixelScale,
            normalizedOverlayFrame: normFrame
        )
    }
}
