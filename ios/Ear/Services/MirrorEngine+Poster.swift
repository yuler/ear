import Foundation

extension MirrorEngine {
    func cancelPosterAttempt(videoId: String) {
        posterTasks[videoId]?.cancel()
        finishedPosterAttempts.remove(videoId)
    }

    func backfillMissingPostersIfNeeded() async {
        let readyItems = localItems.values.filter { $0.state == .ready }
        for rec in readyItems {
            if let thumb = rec.thumbnailFileName,
               await files.thumbnailURL(videoId: rec.videoId, fileName: thumb) != nil {
                continue
            }
            guard let localName = rec.localFileName,
                  let mediaURL = await files.mediaURL(videoId: rec.videoId, fileName: localName) else {
                continue
            }
            guard let jpeg = await posterFrameExtractor(mediaURL),
                  let savedPath = try? await files.writeThumbnail(videoId: rec.videoId, title: rec.title, data: jpeg) else {
                continue
            }
            guard var current = localItems[rec.videoId], current.state == .ready else { continue }
            current.thumbnailFileName = savedPath
            localItems[rec.videoId] = current
            await files.saveLocalItem(current)
            persist()
        }
    }

    func beginPosterAttempt(for item: MirrorItemView) {
        let videoId = item.videoId
        guard posterTasks[videoId] == nil, !finishedPosterAttempts.contains(videoId) else { return }
        if item.thumbnailFileName != nil {
            finishedPosterAttempts.insert(videoId)
            return
        }
        guard let source = item.sources.first(where: \.online),
              let mac = macs.first(where: { $0.id == source.id }),
              let auth = resolveTransferAuth(for: mac.id),
              let remote = (catalogs[mac.id] ?? []).first(where: { $0.videoId == videoId }) else {
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.runPosterAttempt(remote: remote, mac: mac, auth: auth)
        }
        posterTasks[videoId] = task
    }

    func refreshPosterAttempt(remote: RemoteCatalogItem, mac: PairedMac, auth: TransferAuth) async {
        let videoId = remote.videoId
        guard !finishedPosterAttempts.contains(videoId) else { return }
        if posterTasks[videoId] == nil {
            let task = Task { [weak self] in
                guard let self else { return }
                await self.runPosterAttempt(remote: remote, mac: mac, auth: auth)
            }
            posterTasks[videoId] = task
        }
        await posterTasks[videoId]?.value
    }

    private func runPosterAttempt(remote: RemoteCatalogItem, mac: PairedMac, auth: TransferAuth) async {
        let videoId = remote.videoId
        var keepFinished = true
        defer {
            posterTasks[videoId] = nil
            if keepFinished {
                finishedPosterAttempts.insert(videoId)
            }
            if !pausedInBackground {
                scheduleTransfers()
            }
        }

        do {
            let data: Data?
            switch auth {
            case .group(let groupAuth):
                data = try await api.fetchGroupPoster(mac: mac, auth: groupAuth, videoId: videoId)
            case .legacy(let token):
                data = try await api.fetchPoster(mac: mac, token: token, videoId: videoId)
            }
            try Task.checkCancellation()
            guard let data else { return }
            let fileName = try await files.writeThumbnail(videoId: videoId, title: remote.title, data: data)
            try Task.checkCancellation()
            await storePosterFileName(fileName, remote: remote, mac: mac)
        } catch is CancellationError {
            keepFinished = false
        } catch MirrorAPIError.revoked {
            keepFinished = false
            handleSelfRevoked()
        } catch MirrorAPIError.unpaired {
            keepFinished = false
            if isInGroup {
                onlineMacIds.remove(mac.id)
            } else {
                removeMacLocally(id: mac.id, notifyRemovedByPC: true)
            }
        } catch {
            keepFinished = !Task.isCancelled
        }
    }

    private func storePosterFileName(_ fileName: String, remote: RemoteCatalogItem, mac: PairedMac) async {
        let videoId = remote.videoId
        guard localItems[videoId]?.state != .removed else { return }
        let record: LocalItemRecord
        if var current = localItems[videoId] {
            current.thumbnailFileName = fileName
            record = current
        } else {
            record = LocalItemRecord(
                videoId: videoId,
                state: .partial,
                title: remote.title,
                thumbnailUrl: remote.thumbnailUrl,
                url: remote.url,
                site: remote.site,
                durationMs: remote.durationMs,
                videoWidth: remote.videoWidth,
                videoHeight: remote.videoHeight,
                quality: remote.quality,
                subtitleLabel: remote.subtitleLabel,
                subtitleIsAuto: remote.subtitleIsAuto,
                sizeBytes: remote.sizeBytes,
                contentSha256: remote.contentSha256,
                downloadedBytes: 0,
                mediaExt: remote.mediaExt,
                mimeType: remote.mimeType,
                hasCaptions: remote.hasCaptions,
                thumbnailFileName: fileName,
                sourceMacId: mac.id,
                sourceShortName: mac.shortName,
                createdAt: remote.createdAt,
                updatedAt: remote.updatedAt
            )
        }
        localItems[videoId] = record
        await files.saveLocalItem(record)
        guard localItems[videoId]?.state != .removed else { return }
        persist()
    }
}
