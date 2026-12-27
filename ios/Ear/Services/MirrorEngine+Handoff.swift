import Foundation

public enum HandoffPlaybackSource: Equatable, Sendable {
    case localFile(URL)
    case remoteStream(url: URL, headers: [String: String], hubId: String)
}

public struct HandoffPlaybackTarget: Equatable, Sendable {
    public let videoId: String
    public let title: String
    public let positionSec: Double
    public let durationSec: Double?
    public let source: HandoffPlaybackSource
    public let fromDeviceName: String?
    public let captions: LoadedLocalCaptions?
    public let isStreaming: Bool

    public init(
        videoId: String,
        title: String,
        positionSec: Double,
        durationSec: Double? = nil,
        source: HandoffPlaybackSource,
        fromDeviceName: String? = nil,
        captions: LoadedLocalCaptions? = nil,
        isStreaming: Bool
    ) {
        self.videoId = videoId
        self.title = title
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.source = source
        self.fromDeviceName = fromDeviceName
        self.captions = captions
        self.isStreaming = isStreaming
    }
}

extension MirrorEngine {
    public func isVideoReadyLocally(_ videoId: String) -> Bool {
        guard let rec = localItems[videoId] else { return false }
        return rec.state == .ready && rec.localFileName != nil
    }

    public func prioritizeDownload(_ videoId: String) {
        if localItems[videoId]?.state == .removed {
            remirror(videoId: videoId)
        } else {
            prioritize(videoId: videoId)
        }
    }

    /// Stream-then-Mirror Handoff:
    /// - If the video is already `.ready` locally, plays the local file immediately at `session.positionSec`.
    /// - Otherwise, locates an online Hub serving `videoId`, builds an HMAC-signed HTTP Range stream
    ///   request (`AVURLAssetHTTPHeaderFieldsKey`), triggers background mirroring (`prioritizeDownload`),
    ///   and fetches captions immediately so playback + study studio start with zero wait.
    public func prepareHandoffPlayback(for session: NowPlayingPresence) async -> HandoffPlaybackTarget? {
        let videoId = session.videoId
        guard MirrorValidation.isSafeVideoId(videoId) else { return nil }

        // 1. Local file fast path when already downloaded.
        if let rec = localItems[videoId],
           rec.state == .ready,
           let fileName = rec.localFileName,
           let localURL = await files.mediaURL(videoId: videoId, fileName: fileName) {
            let captions = await loadCaptions(for: videoId)
            let resolvedDur = session.durationSec ?? resolvedDurationSec(for: videoId)
            return HandoffPlaybackTarget(
                videoId: videoId,
                title: rec.title.isEmpty ? session.title : rec.title,
                positionSec: max(0, session.positionSec),
                durationSec: resolvedDur,
                source: .localFile(localURL),
                fromDeviceName: session.deviceName,
                captions: captions.sentences.isEmpty ? nil : captions,
                isStreaming: false
            )
        }

        // 2. Remote streaming fallback + background mirror download (Hub first, then online mobile peer).
        guard let auth = activeGroupAuth() else { return nil }

        if let hub = resolveOnlineHub(for: videoId, preferredDeviceId: session.deviceId),
           let signed = api.buildSignedStreamRequest(for: hub, videoId: videoId, auth: auth) {
            prioritizeDownload(videoId)

            let remoteMeta = (catalogs[hub.id] ?? []).first(where: { $0.videoId == videoId })
            let captions = await fetchStreamingCaptions(from: hub, auth: auth, videoId: videoId)
            let title = (remoteMeta?.title.isEmpty == false ? remoteMeta?.title : nil) ?? session.title
            let resolvedDur = session.durationSec ?? resolvedDurationSec(for: videoId)

            return HandoffPlaybackTarget(
                videoId: videoId,
                title: title,
                positionSec: max(0, session.positionSec),
                durationSec: resolvedDur,
                source: .remoteStream(url: signed.url, headers: signed.headers, hubId: hub.id),
                fromDeviceName: session.deviceName,
                captions: captions,
                isStreaming: true
            )
        }

        // 3. Online mobile peer fallback (iPhone <-> iPad when no Hub is online).
        guard let peer = resolveOnlineMobilePeer(for: videoId, preferredDeviceId: session.deviceId) else {
            return nil
        }
        let peerMac = makePairedMac(for: peer)
        guard let signed = api.buildSignedStreamRequest(for: peerMac, videoId: videoId, auth: auth) else {
            return nil
        }

        Task { [weak self] in
            guard let self else { return }
            _ = await self.pullVideoFromMobilePeer(videoId: videoId, peerId: peer.id)
        }

        let peerMeta = (peerCatalogs[peer.id] ?? []).first(where: { $0.videoId == videoId })
        let captions = await fetchStreamingCaptions(from: peerMac, auth: auth, videoId: videoId)
        let title = (peerMeta?.title.isEmpty == false ? peerMeta?.title : nil) ?? session.title
        let resolvedDur = session.durationSec ?? peerMeta?.durationMs.map { Double($0) / 1000.0 } ?? resolvedDurationSec(for: videoId)

        return HandoffPlaybackTarget(
            videoId: videoId,
            title: title,
            positionSec: max(0, session.positionSec),
            durationSec: resolvedDur,
            source: .remoteStream(url: signed.url, headers: signed.headers, hubId: peerMac.id),
            fromDeviceName: session.deviceName,
            captions: captions,
            isStreaming: true
        )
    }

    private func resolveOnlineMobilePeer(for videoId: String, preferredDeviceId: String) -> GroupMember? {
        let onlinePeers = mobilePeers.filter { peer in
            isMobilePeerOnline(peer.id) && !resolvedEndpoints(for: peer).isEmpty
        }
        guard !onlinePeers.isEmpty else { return nil }

        let servingPeers = onlinePeers.filter { peer in
            (peerCatalogs[peer.id] ?? []).contains(where: { $0.videoId == videoId })
                || (peer.inventory ?? []).contains(where: { $0.videoId == videoId })
        }
        if let preferred = servingPeers.first(where: { $0.id == preferredDeviceId }) {
            return preferred
        }
        if let firstServing = servingPeers.first {
            return firstServing
        }
        if let sourcePeer = onlinePeers.first(where: { $0.id == preferredDeviceId }) {
            return sourcePeer
        }
        return nil
    }

    private func resolveOnlineHub(for videoId: String, preferredDeviceId: String) -> PairedMac? {
        let onlineHubs = macs.filter { onlineMacIds.contains($0.id) }
        guard !onlineHubs.isEmpty else { return nil }

        // Prefer an online hub whose catalog explicitly lists this video (prioritizing the handoff source hub).
        let servingHubs = onlineHubs.filter { hub in
            (catalogs[hub.id] ?? []).contains(where: { $0.videoId == videoId })
        }
        if let preferred = servingHubs.first(where: { $0.id == preferredDeviceId }) {
            return preferred
        }
        if let firstServing = servingHubs.first {
            return firstServing
        }
        // Fallback: if the handoff source itself is an online hub (catalog may not have refreshed yet).
        if let sourceHub = onlineHubs.first(where: { $0.id == preferredDeviceId }) {
            return sourceHub
        }
        return nil
    }

    private func fetchStreamingCaptions(
        from hub: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async -> LoadedLocalCaptions? {
        // Check local captions cache first if already written.
        let cached = await loadCaptions(for: videoId)
        if !cached.sentences.isEmpty {
            return cached
        }
        guard let primaryData = try? await api.fetchGroupCaptions(mac: hub, auth: auth, videoId: videoId) else {
            return nil
        }
        let primary = CaptionPlayback.parseCaptionsPayload(primaryData)
        guard !primary.cues.isEmpty else { return nil }

        if let secData = try? await api.fetchGroupSecondaryCaptions(mac: hub, auth: auth, videoId: videoId) {
            let secondary = CaptionPlayback.parseCaptionsPayload(secData)
            if !secondary.cues.isEmpty {
                let aligned = CaptionPlayback.alignSecondaryCues(secondary.cues, to: primary.sentences)
                return LoadedLocalCaptions(
                    videoId: primary.videoId,
                    title: primary.title,
                    track: primary.track,
                    secondaryTrack: secondary.track,
                    cues: primary.cues,
                    secondaryCues: secondary.cues,
                    sentences: aligned
                )
            }
        }
        return primary
    }
}
