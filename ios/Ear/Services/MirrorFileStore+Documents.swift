import Foundation

extension DiskMirrorFileStore {
    public func migrateLegacyFilesIfNeeded(localItems: [String: LocalItemRecord]) async -> [String: LocalItemRecord] {
        var updated = localItems
        try? fm.createDirectory(at: documentsDirectoryURL, withIntermediateDirectories: true)

        for (videoId, record) in localItems where record.state == .ready {
            guard let dir = try? videoDir(videoId: videoId) else { continue }
            var rec = record
            var changed = false

            if let oldMediaName = rec.localFileName, isSafeSingleFileName(oldMediaName) {
                let legacyMediaURL = dir.appendingPathComponent(oldMediaName)
                let publicExistingURL = documentsDirectoryURL.appendingPathComponent(oldMediaName)
                if fm.fileExists(atPath: legacyMediaURL.path) && !fm.fileExists(atPath: publicExistingURL.path) {
                    let ext = (try? sanitizeExt(rec.mediaExt)) ?? legacyMediaURL.pathExtension
                    let newName = Self.publicMediaFileName(title: rec.title, videoId: videoId, ext: ext.isEmpty ? "mp4" : ext)
                    let targetURL = documentsDirectoryURL.appendingPathComponent(newName)
                    if fm.fileExists(atPath: targetURL.path) {
                        try? fm.removeItem(at: targetURL)
                    }
                    if (try? fm.moveItem(at: legacyMediaURL, to: targetURL)) != nil {
                        rec.localFileName = newName
                        changed = true
                    }
                }
            }

            let legacyCapsURL = dir.appendingPathComponent("captions.json")
            if fm.fileExists(atPath: legacyCapsURL.path) {
                try? fm.createDirectory(at: subtitlesRootURL, withIntermediateDirectories: true)
                let relPath = Self.publicCaptionsRelativePath(title: rec.title, videoId: videoId)
                if let targetCapsURL = publicCaptionsURL(relativePath: relPath) {
                    if fm.fileExists(atPath: targetCapsURL.path) {
                        try? fm.removeItem(at: targetCapsURL)
                    }
                    if (try? fm.moveItem(at: legacyCapsURL, to: targetCapsURL)) != nil {
                        rec.captionsFileName = relPath
                        changed = true
                    }
                }
            }

            if changed {
                updated[videoId] = rec
                await saveLocalItem(rec)
            }
        }
        return updated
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
