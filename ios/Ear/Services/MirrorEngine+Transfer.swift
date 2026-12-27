import Foundation

extension MirrorEngine {
    public func scheduleTransfers() {
        guard !pausedInBackground else { return }
        let items = library
        let candidates = items.filter { $0.status == .queued }
        let ordered = candidates.sorted { lhs, rhs in
            let lIdx = priorityQueue.firstIndex(of: lhs.videoId)
            let rIdx = priorityQueue.firstIndex(of: rhs.videoId)
            switch (lIdx, rIdx) {
            case let (l?, r?): return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.updatedAt > rhs.updatedAt
            }
        }

        for item in ordered {
            beginPosterAttempt(for: item)
        }

        for item in ordered {
            if activeVideoIds.count >= MirrorConstants.maxConcurrentTransfers { break }
            guard finishedPosterAttempts.contains(item.videoId) else { continue }
            guard let source = item.sources.first(where: \.online),
                  let mac = macs.first(where: { $0.id == source.id }),
                  let auth = resolveTransferAuth(for: mac.id),
                  let remote = (catalogs[mac.id] ?? []).first(where: { $0.videoId == item.videoId }) else {
                continue
            }
            startTransfer(remote: remote, mac: mac, auth: auth)
        }
    }

    func startTransfer(remote: RemoteCatalogItem, mac: PairedMac, auth: TransferAuth) {
        let videoId = remote.videoId
        guard !activeVideoIds.contains(videoId) else { return }
        activeVideoIds.insert(videoId)
        activeTransferMacs[videoId] = mac.id

        let task = Task { [weak self] in
            guard let self else { return }
            await self.runTransfer(remote: remote, mac: mac, auth: auth)
        }
        activeTasks[videoId] = task
    }

    private func runTransfer(remote: RemoteCatalogItem, mac: PairedMac, auth: TransferAuth) async {
        let videoId = remote.videoId
        defer {
            activeTasks.removeValue(forKey: videoId)
            activeTransferMacs.removeValue(forKey: videoId)
            activeVideoIds.remove(videoId)
            if activeVideoIds.isEmpty {
                transferBytesPerSecond = 0
                endBackgroundGraceTask()
            }
            scheduleTransfers()
        }

        do {
            var offset = await files.partialByteCount(videoId: videoId, ext: remote.mediaExt)
            // If representation digest changed since partial download started, reset cleanly.
            if let existing = localItems[videoId],
               let oldSha = existing.contentSha256,
               let newSha = remote.contentSha256,
               oldSha != newSha {
                await files.removeVideoFiles(
                    videoId: videoId,
                    localFileName: existing.localFileName,
                    captionsFileName: existing.captionsFileName,
                    secondaryCaptionsFileName: existing.secondaryCaptionsFileName,
                    thumbnailFileName: existing.thumbnailFileName,
                    preserveStudyState: true
                )
                finishedPosterAttempts.remove(videoId)
                if var cleared = localItems[videoId] {
                    cleared.thumbnailFileName = nil
                    localItems[videoId] = cleared
                }
                offset = 0
                await refreshPosterAttempt(remote: remote, mac: mac, auth: auth)
            }

            upsertPartialRecord(remote: remote, mac: mac, downloadedBytes: offset)

            while offset < remote.sizeBytes {
                try Task.checkCancellation()
                let chunkStart = ContinuousClock.now
                let end = min(remote.sizeBytes - 1, offset + MirrorConstants.rangeChunkBytes - 1)
                let rangeOptions = MediaRangeOptions(
                    expectedTotalBytes: remote.sizeBytes,
                    expectedContentSha256: remote.contentSha256
                )
                let chunk: Data
                switch auth {
                case .group(let groupAuth):
                    chunk = try await api.fetchGroupMediaRange(
                        mac: mac,
                        auth: groupAuth,
                        videoId: videoId,
                        start: offset,
                        end: end,
                        options: rangeOptions
                    )
                case .legacy(let token):
                    chunk = try await api.fetchMediaRange(
                        mac: mac,
                        token: token,
                        videoId: videoId,
                        start: offset,
                        end: end,
                        options: rangeOptions
                    )
                }
                try Task.checkCancellation()
                offset = try await files.appendMediaChunk(
                    videoId: videoId,
                    ext: remote.mediaExt,
                    data: chunk,
                    expectedOffset: offset
                )
                let elapsed = chunkStart.duration(to: ContinuousClock.now)
                let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                if seconds > 0.001, !chunk.isEmpty {
                    let instant = Double(chunk.count) / seconds
                    transferBytesPerSecond = transferBytesPerSecond > 0
                        ? (transferBytesPerSecond * 0.65 + instant * 0.35)
                        : instant
                }
                upsertPartialRecord(remote: remote, mac: mac, downloadedBytes: offset)
            }

            let finalFileName: String
            if remote.sizeBytes == 0 {
                _ = try await files.appendMediaChunk(videoId: videoId, ext: remote.mediaExt, data: Data(), expectedOffset: 0)
                finalFileName = try await files.finalizeMedia(
                    videoId: videoId,
                    title: remote.title,
                    ext: remote.mediaExt,
                    expectedSha256: nil
                )
            } else {
                finalFileName = try await files.finalizeMedia(
                    videoId: videoId,
                    title: remote.title,
                    ext: remote.mediaExt,
                    expectedSha256: remote.contentSha256
                )
            }

            var captionsFileName: String?
            var captionsSha256: String?
            if remote.hasCaptions {
                let capData: Data?
                switch auth {
                case .group(let groupAuth):
                    capData = try await api.fetchGroupCaptions(mac: mac, auth: groupAuth, videoId: videoId)
                case .legacy(let token):
                    capData = try await api.fetchCaptions(mac: mac, token: token, videoId: videoId)
                }
                if let capData {
                    captionsFileName = try await files.writeCaptions(videoId: videoId, title: remote.title, data: capData)
                    captionsSha256 = remote.captionsSha256 ?? Self.sha256Hex(capData)
                }
            }

            var secondaryCaptionsFileName: String?
            var secondaryCaptionsSha256: String?
            if remote.hasSecondaryCaptions {
                let secData: Data?
                switch auth {
                case .group(let groupAuth):
                    secData = try await api.fetchGroupSecondaryCaptions(mac: mac, auth: groupAuth, videoId: videoId)
                case .legacy(let token):
                    secData = try await api.fetchSecondaryCaptions(mac: mac, token: token, videoId: videoId)
                }
                if let secData {
                    secondaryCaptionsFileName = try? await files.writeSecondaryCaptions(videoId: videoId, title: remote.title, data: secData)
                    if secondaryCaptionsFileName != nil {
                        secondaryCaptionsSha256 = remote.secondaryCaptionsSha256 ?? Self.sha256Hex(secData)
                    }
                }
            }

            var thumbnailFileName = localItems[videoId]?.thumbnailFileName
            if thumbnailFileName == nil {
                var posterData: Data?
                if !remote.thumbnailUrl.isEmpty {
                    posterData = await api.fetchThumbnail(urlString: remote.thumbnailUrl)
                }
                if posterData == nil, let localMediaURL = await files.mediaURL(videoId: videoId, fileName: finalFileName) {
                    posterData = await posterFrameExtractor(localMediaURL)
                }
                if let posterData {
                    thumbnailFileName = try? await files.writeThumbnail(videoId: videoId, title: remote.title, data: posterData)
                }
            }

            let readyRecord = LocalItemRecord(
                videoId: videoId,
                state: .ready,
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
                secondarySubtitleLabel: remote.secondarySubtitleLabel,
                secondarySubtitleIsAuto: remote.secondarySubtitleIsAuto,
                sizeBytes: remote.sizeBytes,
                contentSha256: remote.contentSha256,
                downloadedBytes: remote.sizeBytes,
                mediaExt: remote.mediaExt,
                mimeType: remote.mimeType,
                hasCaptions: captionsFileName != nil || remote.hasCaptions,
                hasSecondaryCaptions: secondaryCaptionsFileName != nil || remote.hasSecondaryCaptions,
                captionsSha256: captionsSha256,
                secondaryCaptionsSha256: secondaryCaptionsSha256,
                localFileName: finalFileName,
                captionsFileName: captionsFileName,
                secondaryCaptionsFileName: secondaryCaptionsFileName,
                thumbnailFileName: thumbnailFileName,
                sourceMacId: mac.id,
                sourceShortName: mac.shortName,
                createdAt: remote.createdAt,
                updatedAt: remote.updatedAt
            )
            localItems[videoId] = readyRecord
            priorityQueue.removeAll { $0 == videoId }
            await files.saveLocalItem(readyRecord)
            persist()
            await refreshAvailableDeviceBytes()

            switch auth {
            case .group(let groupAuth):
                await syncGroupStatus(for: mac, auth: groupAuth)
            case .legacy(let token):
                let counts = macSyncCounts(for: mac.id)
                await api.reportStatus(
                    mac: mac,
                    token: token,
                    syncedCount: counts.done,
                    totalCount: counts.total,
                    background: pausedInBackground,
                    items: buildDeviceInventory()
                )
            }
        } catch is CancellationError {
            persist()
        } catch MirrorAPIError.revoked {
            handleSelfRevoked()
        } catch MirrorAPIError.unpaired {
            if isInGroup {
                onlineMacIds.remove(mac.id)
                if mac.role == .mobile { onlinePeerIds.remove(mac.id) }
                persist()
            } else {
                removeMacLocally(id: mac.id, notifyRemovedByPC: true)
            }
        } catch MirrorAPIError.representationChanged, MirrorFileStoreError.checksumMismatch {
            let existing = localItems[videoId]
            await files.removeVideoFiles(
                videoId: videoId,
                localFileName: existing?.localFileName,
                captionsFileName: existing?.captionsFileName,
                secondaryCaptionsFileName: existing?.secondaryCaptionsFileName,
                thumbnailFileName: existing?.thumbnailFileName,
                preserveStudyState: true
            )
            localItems.removeValue(forKey: videoId)
            persist()
        } catch {
            onlineMacIds.remove(mac.id)
            if mac.role == .mobile { onlinePeerIds.remove(mac.id) }
            persist()
        }
    }

    private func upsertPartialRecord(remote: RemoteCatalogItem, mac: PairedMac, downloadedBytes: Int64) {
        localItems[remote.videoId] = LocalItemRecord(
            videoId: remote.videoId,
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
            secondarySubtitleLabel: remote.secondarySubtitleLabel,
            secondarySubtitleIsAuto: remote.secondarySubtitleIsAuto,
            sizeBytes: remote.sizeBytes,
            contentSha256: remote.contentSha256,
            downloadedBytes: downloadedBytes,
            mediaExt: remote.mediaExt,
            mimeType: remote.mimeType,
            hasCaptions: remote.hasCaptions,
            hasSecondaryCaptions: remote.hasSecondaryCaptions,
            localFileName: nil,
            captionsFileName: nil,
            secondaryCaptionsFileName: nil,
            thumbnailFileName: localItems[remote.videoId]?.thumbnailFileName,
            sourceMacId: mac.id,
            sourceShortName: mac.shortName,
            createdAt: remote.createdAt,
            updatedAt: remote.updatedAt
        )
    }
}
