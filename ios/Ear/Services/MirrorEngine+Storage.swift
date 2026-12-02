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
            rec.state = .removed
            rec.downloadedBytes = 0
            rec.localFileName = nil
            rec.captionsFileName = nil
            rec.thumbnailFileName = nil
            localItems[videoId] = rec
            await files.removeVideoFiles(
                videoId: videoId,
                localFileName: nil,
                captionsFileName: oldCaps,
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
        if activeVideoIds.isEmpty { transferBytesPerSecond = 0 }
        priorityQueue.removeAll { $0 == videoId }

        let before = localItems[videoId]
        pendingDeleteFileRefs[videoId] = (before?.localFileName, before?.captionsFileName)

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

        let currentItems = library
        var toDelete: [(videoId: String, localFileName: String?, captionsFileName: String?)] = []

        for item in currentItems where item.status != .removed {
            let existing = localItems[item.videoId]
            toDelete.append((item.videoId, existing?.localFileName, existing?.captionsFileName))

            let removed = LocalItemRecord(
                videoId: item.videoId,
                state: .removed,
                title: existing?.title ?? item.title,
                thumbnailUrl: existing?.thumbnailUrl ?? item.thumbnailUrl,
                url: existing?.url ?? item.url,
                site: existing?.site ?? item.site,
                durationMs: existing?.durationMs ?? item.durationMs,
                videoWidth: existing?.videoWidth ?? item.videoWidth,
                videoHeight: existing?.videoHeight ?? item.videoHeight,
                quality: existing?.quality ?? item.quality,
                subtitleLabel: existing?.subtitleLabel ?? item.subtitleLabel,
                subtitleIsAuto: existing?.subtitleIsAuto ?? item.subtitleIsAuto,
                sizeBytes: existing?.sizeBytes ?? item.sizeBytes,
                contentSha256: existing?.contentSha256 ?? item.contentSha256,
                downloadedBytes: 0,
                mediaExt: existing?.mediaExt ?? item.mediaExt,
                mimeType: existing?.mimeType ?? item.mimeType,
                hasCaptions: existing?.hasCaptions ?? item.hasCaptions,
                localFileName: nil,
                captionsFileName: nil,
                thumbnailFileName: nil,
                sourceMacId: existing?.sourceMacId,
                sourceShortName: existing?.sourceShortName,
                createdAt: existing?.createdAt ?? item.createdAt,
                updatedAt: existing?.updatedAt ?? item.updatedAt
            )
            localItems[item.videoId] = removed
        }

        for entry in toDelete {
            await files.removeVideoFiles(
                videoId: entry.videoId,
                localFileName: entry.localFileName,
                captionsFileName: entry.captionsFileName,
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
