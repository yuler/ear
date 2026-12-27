// Casting (DLNA + AirPlay) helpers: PlayerController+Casting.swift
// Unified study state & presence sync helpers: PlayerController+StudySync.swift
// Real-time remote playback control helpers: PlayerController+RemoteControl.swift
import AVFoundation
import Foundation
import Observation

/// Intensive listening playback controller backed by `AVPlayer`.
@MainActor
@Observable
public final class PlayerController {
    public let player = AVPlayer()
    public let dlnaController = DLNACastController()

    public private(set) var entry: LibraryEntry?
    public private(set) var mediaURL: URL?
    public private(set) var posterURL: URL?
    public private(set) var isAudioOnly = false
    public private(set) var mediaMissing = false

    public var isPlaying = false
    public var isExternalPlaybackActive = false
    public private(set) var isMuted = false
    public private(set) var volume: Float = 1.0
    public private(set) var rate: PlaybackRate = .x1_0
    public var currentTimeSec: Double = 0
    public var durationSec: Double = 0

    public private(set) var captionTrack: LocalCaptionTrack?
    public private(set) var secondaryTrack: LocalCaptionTrack?
    public private(set) var rawCues: [CaptionCue] = []
    public private(set) var secondaryCues: [CaptionCue] = []
    public private(set) var sentences: [Sentence] = []
    public var activeIndex: Int = 0
    public private(set) var clipEndMs: Int?

    public var sentencePause: Bool = false
    public var loopSentence: Bool = false
    public var maskAll: Bool = true
    public var revealedIndices: Set<Int> = []
    public var sentenceLengthPreset: SentenceLengthPreset = .short
    public var showBilingual: Bool = true
    public var showSubtitlesPanel: Bool = true
    public var blockerEnabled: Bool = false
    public var syncedFromDeviceBanner: String?

    @ObservationIgnored public var onReportNowPlaying: ((NowPlayingPresence?) -> Void)?
    @ObservationIgnored public var onPublishRemoteState: ((RemotePlaybackState?) -> Void)?
    @ObservationIgnored public var localDeviceIdentity: (() -> (id: String, name: String, role: DeviceRole))?
    @ObservationIgnored let injectedStudyStore: StudyStore?
    @ObservationIgnored var activeStudyStore: StudyStore?
    @ObservationIgnored var lastProgressSavedAt: Date?
    @ObservationIgnored var lastPresenceSentAt: Date?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?
    @ObservationIgnored var externalPlaybackObservation: NSKeyValueObservation?
    @ObservationIgnored private var isSeekInFlight = false
    @ObservationIgnored private var seekGeneration = 0
    @ObservationIgnored private var loadGeneration = 0
    @ObservationIgnored private weak var settings: AppSettings?

    public var currentSentence: Sentence? {
        guard !sentences.isEmpty else { return nil }
        let idx = max(0, min(sentences.count - 1, activeIndex))
        return sentences[idx]
    }

    public var canGoPrevSentence: Bool {
        !sentences.isEmpty && activeIndex > 0
    }

    public var canGoNextSentence: Bool {
        !sentences.isEmpty && activeIndex < sentences.count - 1
    }

    public var hasSecondaryCaptions: Bool {
        sentences.contains { !($0.secondaryText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
    }

    public var activeSubtitle: (primary: String, secondary: String?)? {
        CaptionPlayback.activeSubtitle(in: sentences, at: currentTimeSec)
    }

    public init(studyStore: StudyStore? = nil) {
        self.injectedStudyStore = studyStore
        configureCasting()
        installTimeControlObserver()
    }

    // MARK: - Lifecycle

    public func load(
        entry: LibraryEntry,
        mediaURL: URL?,
        posterURL: URL?,
        paths: DataPaths,
        settings: AppSettings,
        startAtSec: Double? = nil
    ) {
        teardown()
        loadGeneration += 1
        let gen = loadGeneration

        self.settings = settings
        self.activeStudyStore = injectedStudyStore ?? StudyStore(paths: paths)
        self.entry = entry
        self.mediaURL = mediaURL
        self.posterURL = posterURL
        self.mediaMissing = (mediaURL == nil)
        self.isAudioOnly = Self.detectAudioOnly(entry: entry, mediaURL: mediaURL)

        self.sentenceLengthPreset = settings.sentenceLengthPreset
        self.showBilingual = settings.showBilingualSubtitles
        self.showSubtitlesPanel = settings.showSubtitlesPanel
        self.blockerEnabled = settings.subtitleBlockerEnabled
        self.maskAll = true
        self.revealedIndices = []
        self.sentencePause = false
        self.loopSentence = false
        self.clipEndMs = nil
        self.activeIndex = 0
        self.currentTimeSec = 0
        self.durationSec = entry.durationMs.map { Double($0) / 1000.0 } ?? 0

        let loaded = CaptionPlayback.loadLocalCaptions(
            for: entry,
            paths: paths,
            preset: sentenceLengthPreset
        )
        self.captionTrack = loaded.track
        self.secondaryTrack = loaded.secondaryTrack
        self.rawCues = loaded.cues
        self.secondaryCues = loaded.secondaryCues
        self.sentences = loaded.sentences

        let resumeSec = resolveInitialPlaybackPosition(for: entry, startAtSec: startAtSec)
        if resumeSec > 0 {
            self.currentTimeSec = resumeSec
            self.activeIndex = CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: resumeSec)
        }
        publishRemoteStateNow()

        guard let mediaURL else { return }

        let item = AVPlayerItem(url: mediaURL)
        player.replaceCurrentItem(with: item)
        player.volume = volume
        player.isMuted = isMuted
        installItemObservers(for: item)

        if resumeSec > 0 {
            let target = CMTime(seconds: resumeSec, preferredTimescale: 600)
            seekGeneration += 1
            let seekGen = seekGeneration
            isSeekInFlight = true
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.seekGeneration == seekGen else { return }
                    self.isSeekInFlight = false
                }
            }
        }

        Task { @MainActor [weak self] in
            guard let self, self.loadGeneration == gen else { return }
            if let assetDuration = try? await item.asset.load(.duration),
               assetDuration.seconds.isFinite, assetDuration.seconds > 0 {
                self.durationSec = assetDuration.seconds
            }
        }
    }

    public func teardown() {
        persistStudyProgressNow()
        reportNowPlayingNow(playing: false)
        publishRemoteStateNow(clearing: true)
        syncedFromDeviceBanner = nil
        lastProgressSavedAt = nil
        lastPresenceSentAt = nil
        loadGeneration += 1
        seekGeneration += 1
        isSeekInFlight = false
        isPlaying = false
        if dlnaController.isCasting {
            dlnaController.stopImmediate()
        }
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
    }

    // MARK: - Playback Controls

    public func togglePlay() {
        guard mediaURL != nil else { return }
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    /// Space: with sentence pause on, a paused player moves to the next sentence.
    /// Matches the desktop player. At the last sentence, replay that sentence.
    public func handleSpace() {
        guard mediaURL != nil else { return }
        if sentences.isEmpty || !sentencePause {
            togglePlay()
            return
        }
        if activeIndex == 0 && !isPlaying && currentTimeSec < 0.2 {
            playSentence(sentences[0])
        } else if !isPlaying {
            if canGoNextSentence {
                nextSentence()
            } else {
                repeatCurrentSentence()
            }
        } else {
            togglePlay()
        }
    }

    public func play() {
        guard mediaURL != nil else { return }
        if durationSec > 0 && currentTimeSec >= durationSec - 0.15 {
            seek(to: 0)
        }
        if (sentencePause || loopSentence), let cur = currentSentence {
            clipEndMs = cur.endMs
        } else {
            clipEndMs = nil
        }
        isPlaying = true
        reportNowPlayingNow(playing: true)
        if dlnaController.isCasting {
            Task { @MainActor [weak self] in
                await self?.dlnaController.play()
            }
        } else {
            startLocalPlayback()
        }
    }

    public func pause() {
        isPlaying = false
        persistStudyProgressNow()
        reportNowPlayingNow(playing: false)
        if dlnaController.isCasting {
            Task { @MainActor [weak self] in
                await self?.dlnaController.pause()
            }
        } else {
            player.pause()
        }
    }

    public func seek(to seconds: Double) {
        syncedFromDeviceBanner = nil
        let clamped = max(0, durationSec > 0 ? min(durationSec, seconds) : seconds)
        currentTimeSec = clamped
        activeIndex = CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: clamped)
        clipEndMs = (sentencePause || loopSentence) ? currentSentence?.endMs : nil
        if isPlaying {
            reportNowPlayingNow(playing: true)
        }

        if dlnaController.isCasting {
            Task { @MainActor [weak self] in
                await self?.dlnaController.seek(to: clamped)
            }
            return
        }

        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        seekGeneration += 1
        let gen = seekGeneration
        isSeekInFlight = true
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.seekGeneration == gen else { return }
                self.isSeekInFlight = false
            }
        }
    }

    public func seek(by deltaSeconds: Double) {
        seek(to: currentTimeSec + deltaSeconds)
    }

    public func setRate(_ newRate: PlaybackRate) {
        rate = newRate
        if isPlaying {
            player.rate = Float(newRate.rawValue)
        }
        publishRemoteStateNow()
    }

    public func stepRate(by delta: Int) {
        setRate(rate.stepped(by: delta))
    }

    public func resetRate() {
        setRate(.x1_0)
    }

    public func toggleMute() {
        isMuted.toggle()
        player.isMuted = isMuted
    }

    public func setVolume(_ newVolume: Float) {
        let clamped = max(0, min(1, newVolume))
        volume = clamped
        player.volume = clamped
        if clamped > 0 && isMuted {
            isMuted = false
            player.isMuted = false
        }
    }

    // MARK: - Sentence Controls

    public func playSentence(_ sentence: Sentence) {
        guard mediaURL != nil else { return }
        activeIndex = sentence.index
        clipEndMs = (sentencePause || loopSentence) ? sentence.endMs : nil
        let startSec = Double(max(0, sentence.startMs)) / 1000.0
        currentTimeSec = startSec
        isPlaying = true
        reportNowPlayingNow(playing: true)

        if dlnaController.isCasting {
            Task { @MainActor [weak self] in
                await self?.dlnaController.seek(to: startSec)
                await self?.dlnaController.play()
            }
            return
        }

        let target = CMTime(seconds: startSec, preferredTimescale: 600)
        seekGeneration += 1
        let gen = seekGeneration
        isSeekInFlight = true

        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.seekGeneration == gen else { return }
                self.isSeekInFlight = false
            }
        }
        startLocalPlayback()
    }

    public func repeatCurrentSentence() {
        if let cur = currentSentence {
            playSentence(cur)
        } else {
            seek(to: 0)
            play()
        }
    }

    public func prevSentence() {
        guard canGoPrevSentence else { return }
        playSentence(sentences[activeIndex - 1])
    }

    public func nextSentence() {
        guard canGoNextSentence else { return }
        playSentence(sentences[activeIndex + 1])
    }

    // MARK: - Intensive Listening Modes

    public func toggleSentencePause() {
        sentencePause.toggle()
        if sentencePause {
            loopSentence = false
        }
        clipEndMs = (sentencePause || loopSentence) ? currentSentence?.endMs : nil
    }

    public func toggleLoopSentence() {
        loopSentence.toggle()
        if loopSentence {
            sentencePause = false
        }
        clipEndMs = (sentencePause || loopSentence) ? currentSentence?.endMs : nil
        publishRemoteStateNow()
    }

    public func toggleMaskAll() {
        maskAll.toggle()
        if !maskAll {
            revealedIndices.removeAll()
        }
    }

    public func toggleRevealSentence(_ index: Int) {
        if maskAll {
            if revealedIndices.contains(index) {
                revealedIndices.remove(index)
            } else {
                revealedIndices.insert(index)
            }
        } else {
            maskAll = true
            revealedIndices = Set(sentences.map(\.index).filter { $0 != index })
        }
    }

    public func isSentenceMasked(_ sentence: Sentence) -> Bool {
        maskAll && !revealedIndices.contains(sentence.index)
    }

    public func toggleBilingual() {
        showBilingual.toggle()
        settings?.showBilingualSubtitles = showBilingual
    }

    public func toggleSubtitlesPanel() {
        showSubtitlesPanel.toggle()
        settings?.showSubtitlesPanel = showSubtitlesPanel
    }

    public func toggleBlocker() {
        blockerEnabled.toggle()
        settings?.subtitleBlockerEnabled = blockerEnabled
    }

    public func setSentenceLengthPreset(_ preset: SentenceLengthPreset) {
        guard preset != sentenceLengthPreset else { return }
        sentenceLengthPreset = preset
        settings?.sentenceLengthPreset = preset
        revealedIndices.removeAll()
        sentences = CaptionPlayback.sentences(
            from: rawCues,
            secondaryCues: secondaryCues,
            preset: preset
        )
        activeIndex = CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: currentTimeSec)
        clipEndMs = (sentencePause || loopSentence) ? currentSentence?.endMs : nil
    }

    // MARK: - Private

    private static func detectAudioOnly(entry: LibraryEntry, mediaURL: URL?) -> Bool {
        if let ext = mediaURL?.pathExtension.lowercased(),
           ["m4a", "mp3", "aac", "opus", "wav", "flac", "ogg"].contains(ext) {
            return true
        }
        if entry.quality?.lowercased() == "audio" {
            return true
        }
        return entry.videoPath == nil && entry.audioPath != nil
    }

    private func installTimeControlObserver() {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] avPlayer, _ in
            let status = avPlayer.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self, self.mediaURL != nil, !self.dlnaController.isCasting else { return }
                switch status {
                case .playing:
                    if !self.isPlaying { self.isPlaying = true }
                case .paused:
                    if self.isPlaying { self.isPlaying = false }
                case .waitingToPlayAtSpecifiedRate:
                    break
                @unknown default:
                    break
                }
            }
        }
    }

    private func installItemObservers(for item: AVPlayerItem) {
        let interval = CMTime(seconds: 0.08, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, !self.isSeekInFlight, !self.dlnaController.isCasting else { return }
                let sec = time.seconds.isFinite ? max(0, time.seconds) : 0
                self.currentTimeSec = sec
                if self.isPlaying {
                    self.maybePersistProgressAndPresenceThrottled()
                }

                let eval = CaptionPlayback.evaluatePlaybackProgress(
                    currentTimeSec: sec,
                    sentences: self.sentences,
                    paused: !self.isPlaying,
                    sentencePause: self.sentencePause,
                    loopSentence: self.loopSentence,
                    clipEndMs: self.clipEndMs,
                    activeIndex: self.activeIndex
                )

                switch eval {
                case .pause(let clearClip):
                    self.pause()
                    if clearClip { self.clipEndMs = nil }
                case .loop(let sentenceIdx):
                    if sentenceIdx >= 0 && sentenceIdx < self.sentences.count {
                        self.playSentence(self.sentences[sentenceIdx])
                    }
                case .advance(let nextIdx, let newEnd, let shouldUpdate):
                    self.activeIndex = nextIdx
                    if shouldUpdate { self.clipEndMs = newEnd }
                case .none(let newEnd, let shouldUpdate):
                    if shouldUpdate { self.clipEndMs = newEnd }
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.loopSentence, let cur = self.currentSentence {
                    self.playSentence(cur)
                } else {
                    self.pause()
                    self.clipEndMs = nil
                }
            }
        }
    }
}
