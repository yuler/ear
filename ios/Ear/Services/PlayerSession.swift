// AirPlay external playback observers: PlayerSession+AirPlay.swift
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

    private(set) var videoId: String?
    private(set) var mediaURL: URL?
    private(set) var thumbURL: URL?
    private(set) var mediaLoadFailed = false

    var isPlaying = false
    var isPlaybackEnded = false
    private(set) var isReadyForVideoPresentation = false
    private(set) var isMuted = false
    var isExternalPlaybackActive = false
    var externalPlaybackDeviceName: String?
    private(set) var rate: PlaybackRate = .x1_0
    var isBoosted2x = false
    var durationSec: Double = 0

    var currentTimeSec: Double { playbackTime.currentTimeSec }

    var studyState = VideoStudyState()
    private(set) var captionTrack: CaptionTrackInfo?
    private(set) var rawCues: [CaptionCue] = []
    private(set) var sentences: [Sentence] = []
    var activeIndex: Int = 0
    private(set) var canGoPrevSentence = false
    private(set) var canGoNextSentence = false
    private(set) var activeTokens: [String] = []
    private(set) var clipEndMs: Int?
    private(set) var sentencePause = false
    var maskAll = true
    var revealedIndices: Set<Int> = []
    var revealedWords: Set<String> = []
    var selectedWord: SelectedWord?

    var isDetailPresented = false
    /// Drives a light (white) system status bar while the video detail has a black top safe area.
    var prefersLightStatusBar = false

    @ObservationIgnored private weak var engine: MirrorEngine?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?
    @ObservationIgnored var externalPlaybackObservation: NSKeyValueObservation?
    @ObservationIgnored var routeChangeObserver: NSObjectProtocol?
    @ObservationIgnored private var loadGeneration: Int = 0
    @ObservationIgnored private var pendingSeekGeneration: Int = 0
    @ObservationIgnored private var isSeekInFlight = false

    var showMiniPlayer: Bool {
        videoId != nil && mediaURL != nil && !isDetailPresented
    }

    var activeItem: MirrorItemView? {
        guard let videoId, let engine else { return nil }
        return engine.library.first { $0.videoId == videoId }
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
        isBoosted2x ? max(2.0, Float(rate.rawValue)) : Float(rate.rawValue)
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
        mediaURL = nil
        thumbURL = nil
        mediaLoadFailed = false
        isPlaybackEnded = false
        isReadyForVideoPresentation = false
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
        }
    }

    func handleDetailDismissed(for dismissedVideoId: String) {
        guard videoId == dismissedVideoId else { return }
        isDetailPresented = false
        prefersLightStatusBar = false
        setTempSpeedBoost(false)
        saveLastPosition()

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
        if videoId != nil {
            saveLastPosition()
        }
        teardownActiveItem(deactivateAudio: true)
        videoId = nil
        mediaURL = nil
        thumbURL = nil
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
        updateNowPlaying()
    }

    func toggleMute() {
        isMuted.toggle()
        player.isMuted = isMuted
    }

    func cycleRate() {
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

    func updateNowPlaying() {
        audioController.updateNowPlaying(
            title: activeItem?.title ?? "Ear",
            subtitle: currentSentence?.text,
            currentTimeSec: currentTimeSec,
            durationSec: durationSec,
            isPlaying: isPlaying,
            rate: Double(effectivePlaybackRate)
        )
    }

    // MARK: - Private Observers

    private func installTimeControlObserver() {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] avPlayer, _ in
            let status = avPlayer.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self, self.mediaURL != nil, !self.dlnaController.isCasting else { return }
                switch status {
                case .playing:
                    if self.isPlaybackEnded {
                        self.isPlaybackEnded = false
                    }
                    if !self.isPlaying {
                        self.isPlaying = true
                        self.updateNowPlaying()
                    }
                case .paused:
                    if self.isPlaying {
                        self.isPlaying = false
                        self.isBoosted2x = false
                        self.saveLastPosition()
                        self.updateNowPlaying()
                    }
                case .waitingToPlayAtSpecifiedRate:
                    break
                @unknown default:
                    break
                }
            }
        }
    }

    private func configureAudioAndObservers(for avItem: AVPlayerItem) {
        audioController.onPlay = { [weak self] in
            guard let self, !self.isPlaying else { return }
            self.togglePlay()
        }
        audioController.onPause = { [weak self] in
            guard let self, self.isPlaying else { return }
            self.togglePlay()
        }
        audioController.onTogglePlayPause = { [weak self] in
            self?.togglePlay()
        }
        audioController.onPreviousSentence = { [weak self] in
            self?.prevSentence()
        }
        audioController.onNextSentence = { [weak self] in
            self?.nextSentence()
        }
        audioController.activate()

        let interval = CMTime(seconds: 0.08, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, !self.isSeekInFlight, !self.dlnaController.isCasting else { return }
                let sec = time.seconds.isFinite ? max(0, time.seconds) : 0
                let eval = CaptionPlayback.evaluatePlaybackProgress(
                    currentTimeSec: sec,
                    sentences: self.sentences,
                    paused: !self.isPlaying,
                    sentencePause: self.sentencePause,
                    clipEndMs: self.clipEndMs,
                    activeIndex: self.activeIndex
                )
                switch eval {
                case .pause(let clearClip):
                    self.pausePlayback()
                    if clearClip { self.clipEndMs = nil }
                case .advance(let nextIdx, let newEnd, let shouldUpdate):
                    self.activeIndex = nextIdx
                    self.refreshActiveTokens()
                    // Assign only on change: @Observable notifies on every write, even nil → nil.
                    if self.selectedWord != nil { self.selectedWord = nil }
                    if shouldUpdate { self.clipEndMs = newEnd }
                    self.updateNowPlaying()
                case .none(let newEnd, let shouldUpdate):
                    if shouldUpdate { self.clipEndMs = newEnd }
                }
                self.refreshPlaybackTime(timeSec: sec)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: avItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.sentences.isEmpty {
                    self.activeIndex = self.sentences.count - 1
                    self.refreshActiveTokens()
                }
                if self.durationSec > 0 {
                    self.refreshPlaybackTime(timeSec: self.durationSec)
                }
                self.pausePlayback(reachedEnd: true)
                self.clipEndMs = nil
            }
        }
    }

    private func teardownActiveItem(deactivateAudio: Bool) {
        pendingSeekGeneration += 1
        isSeekInFlight = false
        if dlnaController.isCasting {
            dlnaController.stopImmediate()
        }
        pipController.detach()
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if deactivateAudio {
            audioController.deactivate()
        }
    }
}
