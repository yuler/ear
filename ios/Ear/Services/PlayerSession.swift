// AirPlay external playback observers: PlayerSession+AirPlay.swift
// Handoff streaming, presence heartbeat, synced notice & study actions: PlayerSession+Handoff.swift
// Player KVO/periodic observers & teardown: PlayerSession+Observers.swift
import AVFoundation
import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class PlayerSession {
    let player = AVPlayer()
    let audioController = AudioSessionController()
    let pipController = PlayerPiPController()
    let dlnaController = DLNACastController()
    let playbackTime = PlaybackTimeState()

    var videoId: String?
    var mediaURL: URL?
    var thumbURL: URL?
    var isStreaming = false
    var mediaLoadFailed = false
    var syncedNotice: SyncedProgressNotice?

    var isPlaying = false
    var isPlaybackEnded = false
    var isReadyForVideoPresentation = false
    private(set) var isMuted = false
    var isExternalPlaybackActive = false
    var externalPlaybackDeviceName: String?
    var rate: PlaybackRate = .x1_0
    var remoteRateOverride: Double?
    var isBoosted2x = false
    var durationSec: Double = 0

    var currentTimeSec: Double { playbackTime.currentTimeSec }

    var studyState = VideoStudyState()
    var captionTrack: CaptionTrackInfo?
    var rawCues: [CaptionCue] = []
    var sentences: [Sentence] = []
    var activeIndex: Int = 0
    var canGoPrevSentence = false
    var canGoNextSentence = false
    var activeTokens: [String] = []
    var clipEndMs: Int?
    var sentencePause = false
    var maskAll = true
    var revealedIndices: Set<Int> = []
    var revealedWords: Set<String> = []
    var selectedWord: SelectedWord?

    var isDetailPresented = false
    /// Drives a light (white) system status bar while the video detail has a black top safe area.
    var prefersLightStatusBar = false

    @ObservationIgnored weak var engine: MirrorEngine?
    @ObservationIgnored var timeObserver: Any?
    @ObservationIgnored var endObserver: NSObjectProtocol?
    @ObservationIgnored var timeControlObservation: NSKeyValueObservation?
    @ObservationIgnored var externalPlaybackObservation: NSKeyValueObservation?
    @ObservationIgnored var routeChangeObserver: NSObjectProtocol?
    @ObservationIgnored var loadGeneration: Int = 0
    @ObservationIgnored var pendingSeekGeneration: Int = 0
    @ObservationIgnored var isSeekInFlight = false
    @ObservationIgnored var handoffTitle: String?
    @ObservationIgnored var stagedHandoffSession: NowPlayingPresence?
    @ObservationIgnored var presenceHeartbeatTask: Task<Void, Never>?
    @ObservationIgnored var syncedNoticeDismissTask: Task<Void, Never>?

    var showMiniPlayer: Bool {
        videoId != nil && mediaURL != nil && !isDetailPresented
    }

    var activeItem: MirrorItemView? {
        guard let videoId, let engine else { return nil }
        return engine.library.first { $0.videoId == videoId }
    }

    var activeTitle: String {
        activeItem?.title ?? handoffTitle ?? "Ear"
    }

    var currentSentence: Sentence? {
        guard !sentences.isEmpty else { return nil }
        let idx = max(0, min(sentences.count - 1, activeIndex))
        return sentences[idx]
    }

    var hasSecondaryCaptions: Bool {
        sentences.contains { !($0.secondaryText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
    }

    var effectivePlaybackRate: Float {
        let base = Float(remoteRateOverride ?? rate.rawValue)
        return isBoosted2x ? max(2.0, base) : base
    }

    init() {
        installTimeControlObserver()
        configureAirPlayPlayback()
    }

    // MARK: - Lifecycle

    /// `loadDelay` defers file loading, caption parsing, and AVPlayerItem setup (after the synchronous
    /// teardown/reset) so they don't compete with the expand animation.
    func open(videoId targetId: String, engine: MirrorEngine, loadDelay: Duration = .zero) async {
        self.engine = engine
        isDetailPresented = true

        // Handoff launch: either jump already-loaded session or open via Stream-then-Mirror.
        if let handoff = consumeStagedHandoff(for: targetId) {
            if videoId == targetId, mediaURL != nil, player.currentItem != nil {
                mediaLoadFailed = false
                if handoff.positionSec > 0 {
                    seek(to: handoff.positionSec)
                }
                if !isPlaying {
                    isPlaybackEnded = false
                    isPlaying = true
                    startLocalPlayback()
                }
                updateNowPlaying()
                startPresenceHeartbeat()
                showSyncedNotice(
                    deviceName: handoff.deviceName,
                    positionSec: handoff.positionSec,
                    isStreaming: isStreaming
                )
                return
            }
            await openHandoff(handoff, engine: engine, loadDelay: loadDelay)
            return
        }

        // Re-expanding the already-loaded session from the miniplayer: zero reload/stutter.
        if videoId == targetId, mediaURL != nil, player.currentItem != nil {
            mediaLoadFailed = false
            updateNowPlaying()
            return
        }

        // Switching to a different video: save previous progress and reset playback observers.
        if videoId != nil {
            saveLastPosition()
        }
        teardownActiveItem(deactivateAudio: false)

        loadGeneration += 1
        let gen = loadGeneration
        videoId = targetId
        handoffTitle = nil
        mediaURL = nil
        thumbURL = nil
        isStreaming = false
        mediaLoadFailed = false
        isPlaybackEnded = false
        isReadyForVideoPresentation = false
        dismissSyncedNotice()
        playbackTime.update(timeSec: 0, activeSentence: nil, tokens: [])
        durationSec = 0
        isBoosted2x = false
        clipEndMs = nil
        activeIndex = 0
        canGoPrevSentence = false
        canGoNextSentence = false
        activeTokens = []
        revealedIndices = []
        revealedWords = []
        selectedWord = nil

        guard let item = engine.library.first(where: { $0.videoId == targetId }) else {
            mediaLoadFailed = true
            return
        }
        if let durationMs = item.durationMs {
            durationSec = Double(durationMs) / 1000.0
        }

        // Resolve local thumbnail before the expand-settle delay so the poster renders immediately.
        thumbURL = await engine.thumbnailURL(for: item)
        guard loadGeneration == gen, !Task.isCancelled else { return }

        if loadDelay > .zero {
            try? await Task.sleep(for: loadDelay)
            guard loadGeneration == gen, !Task.isCancelled else { return }
        }

        let remoteNotice = await engine.syncedStudyNotice(for: targetId)
        let loadedStudy = await engine.loadStudyState(for: targetId)
        guard loadGeneration == gen, !Task.isCancelled else { return }
        studyState = loadedStudy

        let loadedCaptions = await engine.loadCaptions(for: targetId)
        guard loadGeneration == gen, !Task.isCancelled else { return }
        captionTrack = loadedCaptions.track
        rawCues = loadedCaptions.cues
        sentences = loadedCaptions.sentences
        refreshActiveTokens()

        guard let url = await engine.playableURL(for: item) else {
            mediaLoadFailed = true
            return
        }
        guard loadGeneration == gen, !Task.isCancelled else { return }

        let avItem = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: avItem)
        player.isMuted = isMuted
        mediaURL = url

        if let assetDuration = try? await avItem.asset.load(.duration),
           assetDuration.seconds.isFinite, assetDuration.seconds > 0 {
            durationSec = assetDuration.seconds
        }
        guard loadGeneration == gen, !Task.isCancelled else { return }

        if let savedPos = loadedStudy.lastPositionSec,
           savedPos > 0,
           durationSec == 0 || savedPos < max(0, durationSec - 1) {
            let clamped = max(0, durationSec > 0 ? min(durationSec, savedPos) : savedPos)
            let cm = CMTime(seconds: clamped, preferredTimescale: 600)
            activeIndex = CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: clamped)
            refreshActiveTokens()
            refreshPlaybackTime(timeSec: clamped)
            _ = await player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
            guard loadGeneration == gen, !Task.isCancelled else { return }
        }
        studyState.lastOpenedAt = Int64(Date().timeIntervalSince1970 * 1000)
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
            if let remoteNotice {
                showSyncedNotice(
                    deviceName: remoteNotice.deviceName,
                    positionSec: remoteNotice.positionSec,
                    isStreaming: false
                )
            }
        }
    }

    func handleDetailDismissed(for dismissedVideoId: String) {
        guard videoId == dismissedVideoId else { return }
        isDetailPresented = false
        prefersLightStatusBar = false
        setTempSpeedBoost(false)
        saveLastPosition()
        if !isPlaying {
            stopPresenceHeartbeat(clearRemote: true)
        }

        // Keep the bottom mini-player alive regardless of play/pause state so swiping back never
        // drops the card unexpectedly; users close it explicitly via the mini-player X or swipe-away.
        // Only tear down if media never finished loading.
        if mediaURL == nil {
            close()
        }
    }

    func close() {
        loadGeneration += 1
        setTempSpeedBoost(false)
        stopPresenceHeartbeat(clearRemote: true)
        dismissSyncedNotice()
        if videoId != nil {
            saveLastPosition()
        }
        teardownActiveItem(deactivateAudio: true)
        videoId = nil
        handoffTitle = nil
        stagedHandoffSession = nil
        mediaURL = nil
        thumbURL = nil
        isStreaming = false
        mediaLoadFailed = false
        isPlaying = false
        isPlaybackEnded = false
        isReadyForVideoPresentation = false
        playbackTime.update(timeSec: 0, activeSentence: nil, tokens: [])
        durationSec = 0
        captionTrack = nil
        rawCues = []
        sentences = []
        activeIndex = 0
        canGoPrevSentence = false
        canGoNextSentence = false
        activeTokens = []
        clipEndMs = nil
        selectedWord = nil
        isDetailPresented = false
        prefersLightStatusBar = false
        publishRemotePlaybackState()
    }

    // MARK: - Playback Controls

    func togglePlay() {
        if isPlaying {
            pausePlayback()
        } else if isPlaybackEnded || CaptionPlayback.isPlaybackAtEnd(
            currentTimeSec: currentTimeSec,
            durationSec: durationSec,
            isPlaying: false
        ) {
            replay()
        } else {
            if sentencePause, let cur = currentSentence {
                clipEndMs = cur.endMs
            } else {
                clipEndMs = nil
            }
            if isPlaybackEnded { isPlaybackEnded = false }
            isPlaying = true
            if dlnaController.isCasting {
                Task { @MainActor [weak self] in
                    await self?.dlnaController.play()
                }
            } else {
                startLocalPlayback()
            }
            updateNowPlaying()
            startPresenceHeartbeat()
        }
    }

    func replay() {
        if isPlaybackEnded { isPlaybackEnded = false }
        selectedWord = nil
        seek(to: 0)
        if sentencePause, let cur = currentSentence {
            clipEndMs = cur.endMs
        } else {
            clipEndMs = nil
        }
        isPlaying = true
        if dlnaController.isCasting {
            Task { @MainActor [weak self] in
                await self?.dlnaController.play()
            }
        } else {
            startLocalPlayback()
        }
        updateNowPlaying()
        startPresenceHeartbeat()
    }

    func pausePlayback(reachedEnd: Bool = false) {
        isBoosted2x = false
        isPlaying = false
        if dlnaController.isCasting {
            Task { @MainActor [weak self] in
                await self?.dlnaController.pause()
            }
        } else {
            player.pause()
        }
        let nextEnded = CaptionPlayback.isPlaybackAtEnd(
            currentTimeSec: currentTimeSec,
            durationSec: durationSec,
            isPlaying: false,
            reachedEndNotification: reachedEnd
        )
        if isPlaybackEnded != nextEnded {
            isPlaybackEnded = nextEnded
        }
        saveLastPosition()
        stopPresenceHeartbeat(clearRemote: true)
        updateNowPlaying()
    }

    func toggleMute() {
        isMuted.toggle()
        player.isMuted = isMuted
    }

    func cycleRate() {
        remoteRateOverride = nil
        rate = rate.next()
        if isPlaying {
            player.rate = effectivePlaybackRate
        }
        updateNowPlaying()
    }

    func setTempSpeedBoost(_ active: Bool) {
        if active {
            guard isPlaying, !isBoosted2x else { return }
            isBoosted2x = true
            player.rate = effectivePlaybackRate
            updateNowPlaying()
        } else {
            guard isBoosted2x else { return }
            isBoosted2x = false
            if isPlaying {
                player.rate = effectivePlaybackRate
            }
            updateNowPlaying()
        }
    }

    func seek(to seconds: Double) {
        let clamped = max(0, durationSec > 0 ? min(durationSec, seconds) : seconds)
        if dlnaController.isCasting {
            Task { @MainActor [weak self] in
                await self?.dlnaController.seek(to: clamped)
            }
        } else {
            let cm = CMTime(seconds: clamped, preferredTimescale: 600)
            pendingSeekGeneration += 1
            let seekGen = pendingSeekGeneration
            isSeekInFlight = true
            player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.pendingSeekGeneration == seekGen else { return }
                    self.isSeekInFlight = false
                }
            }
        }
        activeIndex = CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: clamped)
        refreshActiveTokens()
        refreshPlaybackTime(timeSec: clamped)
        clipEndMs = nil
        let nextEnded = CaptionPlayback.isPlaybackAtEnd(
            currentTimeSec: clamped,
            durationSec: durationSec,
            isPlaying: isPlaying
        )
        if isPlaybackEnded != nextEnded {
            isPlaybackEnded = nextEnded
        }
        updateNowPlaying()
    }

    func seek(by deltaSec: Double) {
        let target = PlayerGestureMath.clampedSeekTarget(
            current: currentTimeSec,
            delta: deltaSec,
            duration: durationSec
        )
        seek(to: target)
    }

    func playSentence(_ sentence: Sentence) {
        activeIndex = sentence.index
        refreshActiveTokens()
        if selectedWord != nil { selectedWord = nil }
        if isPlaybackEnded { isPlaybackEnded = false }
        clipEndMs = sentencePause ? sentence.endMs : nil
        let targetSec = Double(max(0, sentence.startMs)) / 1000.0
        refreshPlaybackTime(timeSec: targetSec)
        isPlaying = true
        if dlnaController.isCasting {
            Task { @MainActor [weak self] in
                await self?.dlnaController.seek(to: targetSec)
                await self?.dlnaController.play()
            }
        } else {
            let cm = CMTime(seconds: targetSec, preferredTimescale: 600)
            pendingSeekGeneration += 1
            let seekGen = pendingSeekGeneration
            isSeekInFlight = true
            player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.pendingSeekGeneration == seekGen else { return }
                    self.isSeekInFlight = false
                }
            }
            startLocalPlayback()
        }
        updateNowPlaying()
        startPresenceHeartbeat()
    }

    func repeatCurrent() {
        if let cur = currentSentence {
            playSentence(cur)
        } else {
            replay()
        }
    }

    func prevSentence() {
        guard canGoPrevSentence else { return }
        playSentence(sentences[activeIndex - 1])
    }

    func nextSentence() {
        guard canGoNextSentence else { return }
        playSentence(sentences[activeIndex + 1])
    }

    func refreshPlaybackTime(timeSec: Double? = nil, showSubtitles: Bool? = nil) {
        let show = showSubtitles ?? (engine?.settings.showSubtitles ?? true)
        playbackTime.update(
            timeSec: timeSec ?? playbackTime.currentTimeSec,
            activeSentence: show ? currentSentence : nil,
            tokens: show ? activeTokens : []
        )
    }

    func refreshActiveTokens() {
        let nextPrev = !sentences.isEmpty && activeIndex > 0
        let nextNext = !sentences.isEmpty && activeIndex < sentences.count - 1
        if canGoPrevSentence != nextPrev { canGoPrevSentence = nextPrev }
        if canGoNextSentence != nextNext { canGoNextSentence = nextNext }
        if let cur = currentSentence {
            activeTokens = SubtitleStudioHelpers.splitSentenceTokens(cur.text)
        } else {
            activeTokens = []
        }
    }

    func updateNowPlaying() {
        audioController.updateNowPlaying(
            title: activeTitle,
            subtitle: currentSentence?.text,
            currentTimeSec: currentTimeSec,
            durationSec: durationSec,
            isPlaying: isPlaying,
            rate: Double(effectivePlaybackRate)
        )
        publishRemotePlaybackState()
    }
}
