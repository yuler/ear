import Foundation

extension DiskMirrorFileStore {
    public func migrateLegacyFilesIfNeeded(localItems: [String: LocalItemRecord]) async -> [String: LocalItemRecord] {
        var updated = localItems
        try? fm.createDirectory(at: documentsDirectoryURL, withIntermediateDirectories: true)

        for (videoId, record) in localItems where record.state == .ready {
            guard let dir = try? videoDir(videoId: videoId) else { continue }
            var rec = record
            var changed = false

            let ext: String = {
                if let clean = try? sanitizeExt(rec.mediaExt) { return clean }
                if let old = rec.localFileName {
                    let fromName = URL(fileURLWithPath: old).pathExtension
                    if let clean = try? sanitizeExt(fromName) { return clean }
                }
                return "mp4"
            }()
            let newName = Self.publicMediaFileName(title: rec.title, videoId: videoId, ext: ext)
            let targetURL = documentsDirectoryURL.appendingPathComponent(newName)
            let legacyMediaURL: URL? = {
                guard let old = rec.localFileName, isSafeSingleFileName(old) else { return nil }
                return dir.appendingPathComponent(old)
            }()

            if fm.fileExists(atPath: targetURL.path) {
                // Already moved (including a crash after move and before saveLocalItem). Claim it.
                if rec.localFileName != newName {
                    rec.localFileName = newName
                    changed = true
                }
                if let legacyMediaURL,
                   fm.fileExists(atPath: legacyMediaURL.path),
                   legacyMediaURL.standardizedFileURL != targetURL.standardizedFileURL {
                    try? fm.removeItem(at: legacyMediaURL)
                }
            } else if let legacyMediaURL, fm.fileExists(atPath: legacyMediaURL.path) {
                if (try? fm.moveItem(at: legacyMediaURL, to: targetURL)) != nil {
                    rec.localFileName = newName
                    changed = true
                }
            }

            let legacyCapsURL = dir.appendingPathComponent("captions.json")
            let relPath = Self.publicCaptionsRelativePath(title: rec.title, videoId: videoId)
            if let targetCapsURL = publicCaptionsURL(relativePath: relPath) {
                if fm.fileExists(atPath: targetCapsURL.path) {
                    if rec.captionsFileName != relPath {
                        rec.captionsFileName = relPath
                        changed = true
                    }
                    if fm.fileExists(atPath: legacyCapsURL.path),
                       legacyCapsURL.standardizedFileURL != targetCapsURL.standardizedFileURL {
                        try? fm.removeItem(at: legacyCapsURL)
                    }
                } else if fm.fileExists(atPath: legacyCapsURL.path) {
                    try? fm.createDirectory(at: subtitlesRootURL, withIntermediateDirectories: true)
                    if (try? fm.moveItem(at: legacyCapsURL, to: targetCapsURL)) != nil {
                        rec.captionsFileName = relPath
                        changed = true
                    }
                }
            }

            let legacyThumbName: String = {
                if let old = rec.thumbnailFileName, isSafeSingleFileName(old) { return old }
                return "thumb.jpg"
            }()
            let legacyThumbURL = dir.appendingPathComponent(legacyThumbName)
            let relPosterPath = Self.publicPosterRelativePath(title: rec.title, videoId: videoId)
            if let targetPosterURL = publicPosterURL(relativePath: relPosterPath) {
                if fm.fileExists(atPath: targetPosterURL.path) {
                    if rec.thumbnailFileName != relPosterPath {
                        rec.thumbnailFileName = relPosterPath
                        changed = true
                    }
                    if fm.fileExists(atPath: legacyThumbURL.path),
                       legacyThumbURL.standardizedFileURL != targetPosterURL.standardizedFileURL {
                        try? fm.removeItem(at: legacyThumbURL)
                    }
                } else if fm.fileExists(atPath: legacyThumbURL.path) {
                    try? fm.createDirectory(at: postersRootURL, withIntermediateDirectories: true)
                    if (try? fm.moveItem(at: legacyThumbURL, to: targetPosterURL)) != nil {
                        rec.thumbnailFileName = relPosterPath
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
