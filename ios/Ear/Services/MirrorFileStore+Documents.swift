import Foundation

extension DiskMirrorFileStore {
    public func cleanupOrphanedPublicFiles(forRemovedItems localItems: [String: LocalItemRecord]) async {
        for (videoId, rec) in localItems where rec.state == .removed {
            let ext = (try? sanitizeExt(rec.mediaExt)) ?? "mp4"
            let mediaName = rec.localFileName ?? Self.publicMediaFileName(title: rec.title, videoId: videoId, ext: ext)
            let capsName = rec.captionsFileName ?? Self.publicCaptionsRelativePath(title: rec.title, videoId: videoId)
            let secCapsName = rec.secondaryCaptionsFileName ?? Self.publicSecondaryCaptionsRelativePath(title: rec.title, videoId: videoId)
            let posterName = rec.thumbnailFileName ?? Self.publicPosterRelativePath(title: rec.title, videoId: videoId)
            await removeVideoFiles(
                videoId: videoId,
                localFileName: mediaName,
                captionsFileName: capsName,
                secondaryCaptionsFileName: secCapsName,
                thumbnailFileName: posterName,
                preserveStudyState: true
            )
        }
    }

    public func reconcileExternalDeletions(localItems: [String: LocalItemRecord]) async -> Set<String> {
        var missing: Set<String> = []
        for (videoId, record) in localItems where record.state == .ready {
            guard let fileName = record.localFileName else {
                missing.insert(videoId)
                continue
            }
            if await mediaURL(videoId: videoId, fileName: fileName) == nil {
                missing.insert(videoId)
            }
        }
        return missing
    }

    public func availableDeviceBytes() async -> Int64? {
        if let values = try? documentsDirectoryURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let important = values.volumeAvailableCapacityForImportantUsage {
            return important
        }
        if let values = try? documentsDirectoryURL.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let regular = values.volumeAvailableCapacity {
            return Int64(regular)
        }
        return nil
    }
}
