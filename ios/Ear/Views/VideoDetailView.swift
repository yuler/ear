// Dual-zone studio pane and keyboard shortcut triggers: ios/Ear/Views/Player/VideoDetailStudioPane.swift
import AVFoundation
import AVKit
import SwiftUI

struct VideoDetailView: View {
    let videoId: String
    let engine: MirrorEngine
    let onToast: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var player = AVPlayer()
    @State private var audioController = AudioSessionController()
    @State private var pipController = PlayerPiPController()
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?

    @State private var mediaURL: URL?
    @State private var thumbURL: URL?
    @State private var mediaLoadFailed = false
    @State private var isPlaying = false
    @State private var isMuted = false
    @State private var rate: PlaybackRate = .x1_0
    @State private var currentTimeSec: Double = 0
    @State private var durationSec: Double = 0

    @State private var studyState = VideoStudyState()
    @State private var captionTrack: CaptionTrackInfo?
    @State private var rawCues: [CaptionCue] = []
    @State private var rawSentences: [Sentence] = []
    @State private var sentences: [Sentence] = []
    @State private var activeIndex: Int = 0
    @State private var clipEndMs: Int?
    @State private var sentencePause = false
    @State private var maskAll = true
    @State private var revealedIndices: Set<Int> = []
    @State private var revealedWords: Set<String> = []
    @State private var selectedWord: SelectedWord?
    @State private var inspectorCollapsed = false
    @State private var layoutOverride: PlayerLayoutMode?
    @State private var isEditingInlineNote = false

    @State private var fullscreenPresented = false
    @State private var infoPresented = false
    @State private var rawSubsPresented = false
    @State private var noteSheetSentence: Sentence?
    @State private var pullDown = PlayerPullDownState()

    private var copy: AppCopy { AppCopy(engine.settings.language) }
    private var theme: EarTheme { EarTheme(colorScheme: colorScheme) }
    private var item: MirrorItemView? { engine.library.first { $0.videoId == videoId } }
    private var isRegularWidth: Bool { horizontalSizeClass == .regular }
    private var shortcutsDisabled: Bool {
        isEditingInlineNote || infoPresented || rawSubsPresented || noteSheetSentence != nil || fullscreenPresented
    }

    var body: some View {
        GeometryReader { geo in
            let layout = PlayerLayoutMath.computeLayout(
                width: geo.size.width,
                height: geo.size.height,
                topSafeArea: geo.safeAreaInsets.top,
                bottomSafeArea: geo.safeAreaInsets.bottom,
                isRegularHorizontal: isRegularWidth,
                isCompactVertical: verticalSizeClass == .compact,
                mediaAspect: item?.mediaAspect,
                modeOverride: layoutOverride
            )
            let autoMode = PlayerLayoutMath.defaultMode(for: layout.posture)

            VideoDetailStudioPane(
                layout: layout,
                containerSize: geo.size,
                currentSentence: currentSentence,
                sentences: sentences,
                activeIndex: activeIndex,
                currentTimeSec: currentTimeSec,
                isPlaying: isPlaying,
                maskAll: maskAll,
                revealedIndices: revealedIndices,
                revealedWords: revealedWords,
                selectedWord: selectedWord,
                studyState: studyState,
                inspectorCollapsed: $inspectorCollapsed,
                theme: theme,
                copy: copy,
                onWordPress: { cur, tokenIdx, raw, isMasked in
                    handleWordPress(sentence: cur, tokenIdx: tokenIdx, raw: raw, sentenceMasked: isMasked)
                },
                onClearWord: { selectedWord = nil },
                onStarWord: { toggleStarWord($0) },
                onToggleBookmark: { toggleBookmark($0) },
                onToggleReveal: { toggleRevealSentence($0) },
                onRepeatSentence: { repeatCurrent() },
                onCopySentence: { copySentence($0) },
                onPlaySentence: { playSentence($0) },
                onOpenNote: { noteSheetSentence = $0 },
                onNoteChange: { idx, updated in updateNote(for: idx, text: updated) },
                onNoteFocusChange: { isEditingInlineNote = $0 },
                onOpenRawSubtitles: { rawSubsPresented = true },
                stage: {
                    VideoStageView(
                        player: player,
                        item: item,
                        mediaURL: mediaURL,
                        thumbURL: thumbURL,
                        mediaLoadFailed: mediaLoadFailed,
                        isPlaying: isPlaying,
                        isMuted: isMuted,
                        currentTimeSec: currentTimeSec,
                        durationSec: durationSec,
                        sentences: sentences,
                        sentenceLength: studyState.sentenceLength,
                        blockerEnabled: studyState.blockerEnabled,
                        blockerRect: studyState.blockerRect,
                        stageSize: CGSize(width: layout.videoWidth, height: layout.videoHeight),
                        topSafeArea: geo.safeAreaInsets.top,
                        pipController: pipController,
                        showLayoutToggle: layout.canToggleLayout,
                        layoutMode: layout.mode,
                        theme: theme,
                        copy: copy,
                        onBack: { dismiss() },
                        onTogglePlay: { togglePlay() },
                        onSeek: { seek(to: $0) },
                        onToggleMute: { toggleMute() },
                        onTogglePiP: { pipController.togglePiP() },
                        onFullscreen: { fullscreenPresented = true },
                        onToggleLayout: { toggleLayoutMode(current: layout.mode, autoMode: autoMode) },
                        onChangeSentenceLength: { changeSentenceLength($0) },
                        onToggleBlocker: { enabled in
                            studyState.blockerEnabled = enabled
                            persistStudyState()
                        },
                        onCommitBlockerRect: { rect in
                            studyState.blockerRect = rect
                            persistStudyState()
                        },
                        onOpenRawSubtitles: { rawSubsPresented = true },
                        onOpenVideoInfo: { infoPresented = true },
                        pullDown: pullDown
                    )
                },
                dock: {
                    PlayerBottomDockView(
                        isPlaying: isPlaying,
                        hasMedia: mediaURL != nil,
                        hasSentences: !sentences.isEmpty,
                        maskAll: maskAll,
                        sentencePause: sentencePause,
                        rate: rate,
                        isRegularWidth: isRegularWidth,
                        isCompactHeight: layout.isCompactHeight,
                        theme: theme,
                        copy: copy,
                        onToggleMask: { toggleMaskAll() },
                        onPrevSentence: { prevSentence() },
                        onTogglePlay: { togglePlay() },
                        onRepeatCurrent: { repeatCurrent() },
                        onNextSentence: { nextSentence() },
                        onToggleSentencePause: { toggleSentencePause() },
                        onCycleRate: {
                            rate = rate.next()
                            if isPlaying { player.rate = Float(rate.rawValue) }
                            updateNowPlaying()
                        }
                    )
                }
            )
        }
        .background(theme.well)
        .modifier(PlayerDismissModifier(pullDown: pullDown))
        .background {
            if !shortcutsDisabled {
                PlayerKeyboardShortcutTriggers(
                    onTogglePlay: { togglePlay() },
                    onPrevSentence: { prevSentence() },
                    onNextSentence: { nextSentence() },
                    onRepeatCurrent: { repeatCurrent() },
                    onToggleMask: { toggleMaskAll() },
                    onToggleSentencePause: { toggleSentencePause() }
                )
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .modifier(VideoDetailSheetsModifier(
            player: player,
            item: item,
            captionTrack: captionTrack,
            mediaURL: mediaURL,
            rawCues: rawCues,
            sentences: sentences,
            notes: studyState.notes,
            copy: copy,
            infoPresented: $infoPresented,
            rawSubsPresented: $rawSubsPresented,
            noteSheetSentence: $noteSheetSentence,
            fullscreenPresented: $fullscreenPresented,
            onSaveNote: { idx, updated in updateNote(for: idx, text: updated) }
        ))
        .task(id: videoId) {
            await setupMediaAndCaptions()
        }
        .onDisappear {
            saveLastPosition()
            teardownPlayer()
        }
    }

    private var currentSentence: Sentence? {
        guard !sentences.isEmpty else { return nil }
        let idx = max(0, min(sentences.count - 1, activeIndex))
        return sentences[idx]
    }

    private func toggleLayoutMode(current: PlayerLayoutMode, autoMode: PlayerLayoutMode) {
        let next: PlayerLayoutMode = current == .side ? .stacked : .side
        withAnimation(.easeInOut(duration: 0.24)) {
            layoutOverride = (next == autoMode) ? nil : next
        }
    }

    private func toggleMaskAll() {
        maskAll.toggle()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func toggleSentencePause() {
        sentencePause.toggle()
        clipEndMs = sentencePause ? currentSentence?.endMs : nil
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func updateNote(for index: Int, text: String) {
        if studyState.setNote(text, for: index) {
            persistStudyState()
        }
    }

    private func setupMediaAndCaptions() async {
        guard let item else { return }
        if let durationMs = item.durationMs, durationSec == 0 {
            durationSec = Double(durationMs) / 1000.0
        }

        let loadedStudy = await engine.loadStudyState(for: videoId)
        studyState = loadedStudy
        thumbURL = await engine.thumbnailURL(for: item)

        let loadedCaptions = await engine.loadCaptions(for: videoId, mode: loadedStudy.sentenceLength)
        captionTrack = loadedCaptions.track
        rawCues = loadedCaptions.cues
        rawSentences = loadedCaptions.rawSentences
        sentences = loadedCaptions.sentences
        activeIndex = 0
        revealedIndices = []
        revealedWords = []
        selectedWord = nil

        guard let url = await engine.playableURL(for: item) else {
            mediaLoadFailed = true
            return
        }
        mediaURL = url
        let avItem = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: avItem)
        player.isMuted = isMuted

        if let assetDuration = try? await avItem.asset.load(.duration), assetDuration.seconds.isFinite, assetDuration.seconds > 0 {
            durationSec = assetDuration.seconds
        }

        if let savedPos = loadedStudy.lastPositionSec, savedPos > 0, durationSec == 0 || savedPos < max(0, durationSec - 1) {
            seek(to: savedPos)
        }
        studyState.lastOpenedAt = Int64(Date().timeIntervalSince1970 * 1000)
        studyState.totalSentences = sentences.isEmpty ? nil : sentences.count
        studyState.lastSentenceIndex = sentences.isEmpty ? nil : activeIndex
        persistStudyState()

        audioController.onPlay = { if !isPlaying { togglePlay() } }
        audioController.onPause = { if isPlaying { togglePlay() } }
        audioController.onTogglePlayPause = { togglePlay() }
        audioController.onPreviousSentence = { prevSentence() }
        audioController.onNextSentence = { nextSentence() }
        audioController.activate()

        pipController.onPlaybackStateChange = { playing in
            if playing != isPlaying {
                isPlaying = playing
                if !playing {
                    saveLastPosition()
                }
                updateNowPlaying()
            }
        }

        let interval = CMTime(seconds: 0.08, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [self] time in
            Task { @MainActor in
                let sec = time.seconds.isFinite ? max(0, time.seconds) : 0
                currentTimeSec = sec
                let eval = CaptionSegmentation.evaluatePlaybackProgress(
                    currentTimeSec: sec,
                    sentences: sentences,
                    paused: !isPlaying,
                    sentencePause: sentencePause,
                    clipEndMs: clipEndMs,
                    activeIndex: activeIndex
                )
                switch eval {
                case .pause(let clearClip):
                    pausePlayback()
                    if clearClip { clipEndMs = nil }
                case .advance(let nextIdx, let newEnd, let shouldUpdate):
                    activeIndex = nextIdx
                    selectedWord = nil
                    if shouldUpdate { clipEndMs = newEnd }
                    updateNowPlaying()
                case .none(let newEnd, let shouldUpdate):
                    if shouldUpdate { clipEndMs = newEnd }
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: avItem,
            queue: .main
        ) { _ in
            Task { @MainActor in
                if durationSec > 0 {
                    currentTimeSec = durationSec
                }
                if !sentences.isEmpty {
                    activeIndex = sentences.count - 1
                }
                pausePlayback()
                clipEndMs = nil
            }
        }
        updateNowPlaying()

        // Auto-play on enter once media is loaded.
        if !Task.isCancelled {
            clipEndMs = sentencePause ? currentSentence?.endMs : nil
            isPlaying = true
            player.playImmediately(atRate: Float(rate.rawValue))
            updateNowPlaying()
        }
    }

    private func teardownPlayer() {
        pipController.detach()
        player.pause()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        audioController.deactivate()
    }

    private func togglePlay() {
        if isPlaying {
            pausePlayback()
        } else {
            if sentencePause, let cur = currentSentence {
                clipEndMs = cur.endMs
            } else {
                clipEndMs = nil
            }
            isPlaying = true
            player.playImmediately(atRate: Float(rate.rawValue))
            updateNowPlaying()
        }
    }

    private func pausePlayback() {
        isPlaying = false
        player.pause()
        saveLastPosition()
        updateNowPlaying()
    }

    private func toggleMute() {
        isMuted.toggle()
        player.isMuted = isMuted
    }

    private func seek(to seconds: Double) {
        currentTimeSec = seconds
        let cm = CMTime(seconds: seconds, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        activeIndex = CaptionSegmentation.findSentenceIndexAtTime(sentences, currentTimeSec: seconds)
        clipEndMs = nil
        updateNowPlaying()
    }

    private func playSentence(_ sentence: Sentence) {
        activeIndex = sentence.index
        selectedWord = nil
        clipEndMs = sentencePause ? sentence.endMs : nil
        let targetSec = Double(max(0, sentence.startMs)) / 1000.0
        currentTimeSec = targetSec
        let cm = CMTime(seconds: targetSec, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        isPlaying = true
        player.playImmediately(atRate: Float(rate.rawValue))
        updateNowPlaying()
    }

    private func repeatCurrent() {
        if let cur = currentSentence {
            playSentence(cur)
        } else {
            seek(to: 0)
            isPlaying = true
            player.playImmediately(atRate: Float(rate.rawValue))
        }
    }

    private func prevSentence() {
        let idx = activeIndex - 1
        if idx >= 0, idx < sentences.count {
            playSentence(sentences[idx])
        } else {
            repeatCurrent()
        }
    }

    private func nextSentence() {
        let idx = activeIndex + 1
        if idx < sentences.count {
            playSentence(sentences[idx])
        } else {
            repeatCurrent()
        }
    }

    private func changeSentenceLength(_ mode: SentenceLengthMode) {
        guard mode != studyState.sentenceLength else { return }
        studyState.sentenceLength = mode
        persistStudyState()
        sentences = CaptionSegmentation.resegmentSentences(
            cues: rawCues,
            fallbackSentences: rawSentences,
            mode: mode
        )
        revealedIndices = []
        revealedWords = []
        selectedWord = nil
        activeIndex = CaptionSegmentation.findSentenceIndexAtTime(sentences, currentTimeSec: currentTimeSec)
        clipEndMs = sentencePause ? currentSentence?.endMs : nil
    }

    private func handleWordPress(sentence: Sentence, tokenIdx: Int, raw: String, sentenceMasked: Bool) {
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

    private func toggleRevealSentence(_ idx: Int) {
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

    private func toggleBookmark(_ idx: Int) {
        studyState.toggleBookmark(idx)
        persistStudyState()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func toggleStarWord(_ raw: String) {
        if studyState.toggleStarWord(raw) {
            persistStudyState()
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private func copySentence(_ sentence: Sentence) {
        UIPasteboard.general.string = sentence.text
        onToast(copy.toastCopied)
    }

    private func saveLastPosition() {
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

    private func persistStudyState() {
        engine.saveStudyState(studyState, for: videoId, durationSec: durationSec)
    }

    private func updateNowPlaying() {
        audioController.updateNowPlaying(
            title: item?.title ?? "Ear",
            subtitle: currentSentence?.text,
            currentTimeSec: currentTimeSec,
            durationSec: durationSec,
            isPlaying: isPlaying,
            rate: rate.rawValue
        )
    }
}
