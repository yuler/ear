import Foundation

extension MirrorEngine {
    public func refreshAvailableDeviceBytes() async {
        availableDeviceBytes = await files.availableDeviceBytes()
    }

    public func reconcileExternalDeletions() async {
        let missing = await files.reconcileExternalDeletions(localItems: localItems)
        guard !missing.isEmpty else { return }
        for videoId in missing {
            guard var rec = localItems[videoId], rec.state == .ready else { continue }
            let oldCaps = rec.captionsFileName
            let oldSecCaps = rec.secondaryCaptionsFileName
            let oldThumb = rec.thumbnailFileName
            rec.state = .removed
            rec.downloadedBytes = 0
            rec.localFileName = nil
            rec.captionsFileName = nil
            rec.secondaryCaptionsFileName = nil
            rec.thumbnailFileName = nil
            localItems[videoId] = rec
            await files.removeVideoFiles(
                videoId: videoId,
                localFileName: nil,
                captionsFileName: oldCaps,
                secondaryCaptionsFileName: oldSecCaps,
                thumbnailFileName: oldThumb,
                preserveStudyState: true
            )
        }
        persist()
    }

    public func deleteLocal(videoId: String) -> LocalItemRecord? {
        activeTasks[videoId]?.cancel()
        activeTasks.removeValue(forKey: videoId)
        activeTransferMacs.removeValue(forKey: videoId)
        activeVideoIds.remove(videoId)
        cancelPosterAttempt(videoId: videoId)
        if activeVideoIds.isEmpty { transferBytesPerSecond = 0 }
        priorityQueue.removeAll { $0 == videoId }

        let before = localItems[videoId]
        pendingDeleteFileRefs[videoId] = (
            before?.localFileName,
            before?.captionsFileName,
            before?.secondaryCaptionsFileName,
            before?.thumbnailFileName
        )

        let existing = before ?? library.first(where: { $0.videoId == videoId }).map { item in
            LocalItemRecord(
                videoId: item.videoId,
                state: .removed,
                title: item.title,
                thumbnailUrl: item.thumbnailUrl,
                url: item.url,
                site: item.site,
                durationMs: item.durationMs,
                videoWidth: item.videoWidth,
                videoHeight: item.videoHeight,
                quality: item.quality,
                subtitleLabel: item.subtitleLabel,
                subtitleIsAuto: item.subtitleIsAuto,
                sizeBytes: item.sizeBytes,
                contentSha256: item.contentSha256,
                downloadedBytes: 0,
                mediaExt: item.mediaExt,
                mimeType: item.mimeType,
                hasCaptions: item.hasCaptions,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt
            )
        }
        if var updated = existing {
            updated.state = .removed
            updated.downloadedBytes = 0
            updated.localFileName = nil
            updated.captionsFileName = nil
            updated.secondaryCaptionsFileName = nil
            updated.thumbnailFileName = nil
            localItems[videoId] = updated
        }
        persist()
        return before
    }

    public func restoreLocal(videoId: String, previous: LocalItemRecord?) {
        pendingDeleteFileRefs.removeValue(forKey: videoId)
        if let previous {
            localItems[videoId] = previous
        } else {
            localItems.removeValue(forKey: videoId)
        }
        persist()
        scheduleTransfers()
    }

    public func commitDeleteFiles(videoId: String) async {
        let refs = pendingDeleteFileRefs.removeValue(forKey: videoId)
        guard localItems[videoId]?.state == .removed else { return }
        await files.removeVideoFiles(
            videoId: videoId,
            localFileName: refs?.localFileName,
            captionsFileName: refs?.captionsFileName,
            secondaryCaptionsFileName: refs?.secondaryCaptionsFileName,
            thumbnailFileName: refs?.thumbnailFileName,
            preserveStudyState: true
        )
        await refreshAvailableDeviceBytes()
    }

    @discardableResult
    public func clearAllDownloads() async -> (count: Int, freedBytes: Int64) {
        let summary = storageSummary
        cancelAllTransfers()
        priorityQueue.removeAll()
        pendingDeleteFileRefs.removeAll()

        var toDelete: [(videoId: String, localFileName: String?, captionsFileName: String?, secondaryCaptionsFileName: String?, thumbnailFileName: String?)] = []

        // Only clear ready/partial downloads. Queued/away catalog items stay eligible for auto-sync.
        for (videoId, existing) in localItems where existing.state == .ready || existing.state == .partial {
            toDelete.append((videoId, existing.localFileName, existing.captionsFileName, existing.secondaryCaptionsFileName, existing.thumbnailFileName))

            var removed = existing
            removed.state = .removed
            removed.downloadedBytes = 0
            removed.localFileName = nil
            removed.captionsFileName = nil
            removed.secondaryCaptionsFileName = nil
            removed.thumbnailFileName = nil
            localItems[videoId] = removed
        }

        for entry in toDelete {
            await files.removeVideoFiles(
                videoId: entry.videoId,
                localFileName: entry.localFileName,
                captionsFileName: entry.captionsFileName,
                secondaryCaptionsFileName: entry.secondaryCaptionsFileName,
                thumbnailFileName: entry.thumbnailFileName,
                preserveStudyState: true
            )
        }

        persist()
        await refreshAvailableDeviceBytes()
        return (summary.readyCount, summary.totalBytes)
    }

    public func remirror(videoId: String) {
        if localItems[videoId]?.state == .removed {
            localItems.removeValue(forKey: videoId)
            persist()
        }
        prioritize(videoId: videoId)
    }
}
