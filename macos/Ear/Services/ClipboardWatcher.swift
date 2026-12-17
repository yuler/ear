import AppKit
import Foundation
import Observation

public struct DetectedClipboardVideo: Sendable, Equatable {
    public let videoId: String
    public let rawUrl: String
    public let thumbnailUrl: String

    public init(videoId: String, rawUrl: String) {
        self.videoId = videoId
        self.rawUrl = rawUrl
        self.thumbnailUrl = YouTubeURLParser.defaultThumbnailURL(videoId: videoId)
    }
}

/// Inspects `NSPasteboard` on app activation for YouTube URLs with dedupe & dismiss tracking.
@MainActor
@Observable
public final class ClipboardWatcher {
    public private(set) var detectedVideo: DetectedClipboardVideo?

    private let readClipboard: () -> (text: String?, changeCount: Int)
    private var lastCheckedChangeCount: Int?
    private var dismissedVideoIds: Set<String> = []
    private var lastHandledVideoId: String?

    public init(
        readClipboard: @escaping () -> (text: String?, changeCount: Int) = {
            let pb = NSPasteboard.general
            return (pb.string(forType: .string), pb.changeCount)
        }
    ) {
        self.readClipboard = readClipboard
    }

    /// Checks the clipboard when `enabled` is true, skipping duplicates, dismissed videos,
    /// and videos already present in `existingVideoIds`.
    public func checkClipboard(enabled: Bool, existingVideoIds: Set<String>) {
        guard enabled else {
            detectedVideo = nil
            return
        }

        let snapshot = readClipboard()
        if let lastCount = lastCheckedChangeCount, lastCount == snapshot.changeCount {
            if let current = detectedVideo, existingVideoIds.contains(current.videoId) {
                detectedVideo = nil
            }
            return
        }
        lastCheckedChangeCount = snapshot.changeCount

        guard let rawText = snapshot.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawText.isEmpty,
              let videoId = YouTubeURLParser.extractVideoId(from: rawText, requireURL: true) else {
            detectedVideo = nil
            return
        }

        if dismissedVideoIds.contains(videoId) || existingVideoIds.contains(videoId) || lastHandledVideoId == videoId {
            detectedVideo = nil
            return
        }

        detectedVideo = DetectedClipboardVideo(videoId: videoId, rawUrl: rawText)
    }

    public func dismissCurrent() {
        if let current = detectedVideo {
            dismissedVideoIds.insert(current.videoId)
        }
        detectedVideo = nil
    }

    public func markImported(videoId: String) {
        lastHandledVideoId = videoId
        if detectedVideo?.videoId == videoId {
            detectedVideo = nil
        }
    }
}
