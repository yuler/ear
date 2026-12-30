import AVFoundation
import Foundation
import UIKit

public struct SyncedProgressNotice: Equatable, Identifiable, Sendable {
    public let id = UUID()
    public let deviceName: String
    public let positionSec: Double
    public let isStreaming: Bool

    public init(deviceName: String, positionSec: Double, isStreaming: Bool = false) {
        self.deviceName = deviceName
        self.positionSec = positionSec
        self.isStreaming = isStreaming
    }
}

extension PlayerSession {
    // MARK: - Handoff Staging & Opening

    func stageHandoff(_ session: NowPlayingPresence) {
        stagedHandoffSession = session
    }

    func consumeStagedHandoff(for targetId: String) -> NowPlayingPresence? {
        guard let staged = stagedHandoffSession, staged.videoId == targetId else {
            return nil
        }
        stagedHandoffSession = nil
        return staged
    }

    func openHandoff(
        _ session: NowPlayingPresence,
        engine: MirrorEngine,
        loadDelay: Duration = .zero
    ) async {
        self.engine = engine
        isDetailPresented = true

        if videoId != nil {
            saveLastPosition()
        }
        teardownActiveItem(deactivateAudio: false)

        loadGeneration += 1
        let gen = loadGeneration
        let targetId = session.videoId
        videoId = targetId
        handoffTitle = session.title
        mediaURL = nil
        thumbURL = nil
        isStreaming = false
        mediaLoadFailed = false
        isPlaybackEnded = false
        isReadyForVideoPresentation = false
        dismissSyncedNotice()
        playbackTime.update(timeSec: 0, activeSentence: nil, tokens: [])
        durationSec = session.durationSec ?? 0
        isBoosted2x = false
        clipEndMs = nil
        activeIndex = 0
        canGoPrevSentence = false
        canGoNextSentence = false
        activeTokens = []
        revealedIndices = []
        revealedWords = []
        selectedWord = nil

        if let item = engine.library.first(where: { $0.videoId == targetId }) {
            if durationSec <= 0, let durationMs = item.durationMs {
                durationSec = Double(durationMs) / 1000.0
            }
            thumbURL = await engine.thumbnailURL(for: item)
            guard loadGeneration == gen, !Task.isCancelled else { return }
        }

        if loadDelay > .zero {
            try? await Task.sleep(for: loadDelay)
            guard loadGeneration == gen, !Task.isCancelled else { return }
        }

        guard let target = await engine.prepareHandoffPlayback(for: session) else {
            mediaLoadFailed = true
            return
        }
        guard loadGeneration == gen, !Task.isCancelled else { return }

        handoffTitle = target.title
        isStreaming = target.isStreaming
        if let targetDur = target.durationSec, targetDur > 0 {
            durationSec = targetDur
        }

        let loadedStudy = await engine.loadStudyState(for: targetId)
        guard loadGeneration == gen, !Task.isCancelled else { return }
        studyState = loadedStudy

        let resolvedCaptions: LoadedLocalCaptions
        if let targetCaps = target.captions, !targetCaps.sentences.isEmpty {
            resolvedCaptions = targetCaps
        } else {
            resolvedCaptions = await engine.loadCaptions(for: targetId)
        }
        guard loadGeneration == gen, !Task.isCancelled else { return }
        captionTrack = resolvedCaptions.track
        rawCues = resolvedCaptions.cues
        sentences = resolvedCaptions.sentences
        refreshActiveTokens()

        let avItem: AVPlayerItem
        switch target.source {
        case .localFile(let fileURL):
            avItem = AVPlayerItem(url: fileURL)
            mediaURL = fileURL
        case .remoteStream(let streamURL, let headers, _):
            let asset = AVURLAsset(
                url: streamURL,
                options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
            )
            avItem = AVPlayerItem(asset: asset)
            mediaURL = streamURL
        }

        player.replaceCurrentItem(with: avItem)
        player.isMuted = isMuted

        if let assetDuration = try? await avItem.asset.load(.duration),
           assetDuration.seconds.isFinite, assetDuration.seconds > 0 {
            durationSec = assetDuration.seconds
        }
        guard loadGeneration == gen, !Task.isCancelled else { return }

        let targetPos = max(0, target.positionSec)
        if targetPos > 0, durationSec == 0 || targetPos < max(0, durationSec - 1) {
            let clamped = durationSec > 0 ? min(durationSec, targetPos) : targetPos
            let cm = CMTime(seconds: clamped, preferredTimescale: 600)
            activeIndex = CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: clamped)
            refreshActiveTokens()
            refreshPlaybackTime(timeSec: clamped)
            _ = await player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
            guard loadGeneration == gen, !Task.isCancelled else { return }
        }

        studyState.lastOpenedAt = Int64(Date().timeIntervalSince1970 * 1000)
        if targetPos > 0 {
            studyState.lastPositionSec = targetPos
        }
        studyState.totalSentences = sentences.isEmpty ? nil : sentences.count
        studyState.lastSentenceIndex = sentences.isEmpty ? nil : activeIndex
        persistStudyState()

        configureAudioAndObservers(for: avItem)
        updateNowPlaying()

        if !Task.isCancelled, loadGeneration == gen {
            clipEndMs = sentencePause ? currentSentence?.endMs : nil
            isPlaybackEnded = false
            isReadyForVideoPresentation = true
            isPlaying = true
            startLocalPlayback()
            updateNowPlaying()
            startPresenceHeartbeat()
            if let fromName = target.fromDeviceName, !fromName.isEmpty {
                showSyncedNotice(
                    deviceName: fromName,
                    positionSec: targetPos,
                    isStreaming: target.isStreaming
                )
            }
        }
    }

    // MARK: - Synced Progress Notice

    func showSyncedNotice(deviceName: String, positionSec: Double, isStreaming: Bool) {
        syncedNoticeDismissTask?.cancel()
        let notice = SyncedProgressNotice(
            deviceName: deviceName,
            positionSec: positionSec,
            isStreaming: isStreaming
        )
        syncedNotice = notice
        let noticeId = notice.id
        syncedNoticeDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.2))
            guard let self, !Task.isCancelled, self.syncedNotice?.id == noticeId else { return }
            self.syncedNotice = nil
        }
    }

    func dismissSyncedNotice() {
        syncedNoticeDismissTask?.cancel()
        syncedNoticeDismissTask = nil
        if syncedNotice != nil {
            syncedNotice = nil
        }
    }

    // MARK: - Group NowPlayingPresence Heartbeat

    func startPresenceHeartbeat() {
        reportPresenceNow(isPlaying: true)
        presenceHeartbeatTask?.cancel()
        presenceHeartbeatTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self, !Task.isCancelled else { return }
                guard self.isPlaying, self.videoId != nil else { return }
                self.reportPresenceNow(isPlaying: true)
            }
        }
    }

    func stopPresenceHeartbeat(clearRemote: Bool) {
        presenceHeartbeatTask?.cancel()
        presenceHeartbeatTask = nil
        if clearRemote {
            engine?.reportNowPlaying(nil)
        }
    }

    func reportPresenceNow(isPlaying playing: Bool) {
        guard let engine, engine.isInGroup, let videoId else { return }
        let presence = NowPlayingPresence(
            deviceId: engine.effectiveSelfDeviceId,
            deviceName: engine.effectiveSelfDeviceName,
            role: .mobile,
            videoId: videoId,
            title: activeTitle,
            positionSec: max(0, currentTimeSec),
            durationSec: max(0, durationSec),
            isPlaying: playing,
            updatedAt: Int64(Date().timeIntervalSince1970)
        )
        engine.reportNowPlaying(presence)
        publishRemotePlaybackState()
    }

    // MARK: - Study Actions

    func toggleMaskAll() {
        maskAll.toggle()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func toggleSentencePause() {
        sentencePause.toggle()
        clipEndMs = sentencePause ? currentSentence?.endMs : nil
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func updateNote(for index: Int, text: String) {
        if studyState.setNote(text, for: index) {
            persistStudyState()
        }
    }

    func setBlockerEnabled(_ enabled: Bool) {
        studyState.blockerEnabled = enabled
        persistStudyState()
    }

    func commitBlockerRect(_ rect: SubtitleBlockerRect) {
        studyState.blockerRect = rect
        persistStudyState()
    }

    func handleWordPress(sentence: Sentence, tokenIdx: Int, raw: String, sentenceMasked: Bool) {
        let key = "\(sentence.index):\(tokenIdx)"
        if sentenceMasked && !revealedWords.contains(key) {
            revealedWords.insert(key)
            selectedWord = SelectedWord(sentenceIdx: sentence.index, tokenIdx: tokenIdx, raw: raw)
            UISelectionFeedbackGenerator().selectionChanged()
            return
        }
        if let sel = selectedWord, sel.sentenceIdx == sentence.index, sel.tokenIdx == tokenIdx {
            selectedWord = nil
        } else {
            selectedWord = SelectedWord(sentenceIdx: sentence.index, tokenIdx: tokenIdx, raw: raw)
        }
    }

    func toggleRevealSentence(_ idx: Int) {
        if maskAll {
            if revealedIndices.contains(idx) {
                revealedIndices.remove(idx)
            } else {
                revealedIndices.insert(idx)
            }
        } else {
            maskAll = true
            revealedIndices.remove(idx)
        }
    }

    func toggleBookmark(_ idx: Int) {
        studyState.toggleBookmark(idx)
        persistStudyState()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func toggleStarWord(_ raw: String) {
        if studyState.toggleStarWord(raw) {
            persistStudyState()
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    func saveLastPosition() {
        guard videoId != nil else { return }
        studyState.lastOpenedAt = Int64(Date().timeIntervalSince1970 * 1000)
        if currentTimeSec > 0 {
            studyState.lastPositionSec = currentTimeSec
        }
        if !sentences.isEmpty {
            studyState.lastSentenceIndex = activeIndex
            studyState.totalSentences = sentences.count
        }
        persistStudyState()
    }

    func persistStudyState() {
        guard let videoId, let engine else { return }
        engine.saveStudyState(studyState, for: videoId, durationSec: durationSec)
    }
}
