import Foundation

/// Pure-function caption loading, sentence segmentation, bilingual alignment,
/// active cue lookup, and intensive listening playback evaluation.
public enum CaptionPlayback {
    public static func difficulty(fromWpm wpm: Double) -> SentenceDifficulty {
        if wpm < 145 { return .easy }
        if wpm <= 180 { return .optimal }
        return .hard
    }

    public static func isCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x3040...0x30FF).contains(v) ||
                (0x3400...0x4DBF).contains(v) ||
                (0x4E00...0x9FFF).contains(v)
        }
    }

    public static func countWords(_ text: String) -> Int {
        if isCJK(text) {
            let stripSet = CharacterSet.whitespacesAndNewlines
                .union(CharacterSet(charactersIn: ".,!?;:()[]{}\"'，。！？；：、（）「」"))
            return text.unicodeScalars.filter { !stripSet.contains($0) }.count
        }
        return text.split(whereSeparator: \.isWhitespace).count
    }

    private static func joinTextParts(_ parts: [String]) -> String {
        var out = ""
        var prev = ""
        for raw in parts {
            let piece = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !piece.isEmpty, piece != prev else { continue }
            if out.isEmpty {
                out = piece
            } else {
                let lastChar = out.last.map(String.init) ?? ""
                let firstChar = piece.first.map(String.init) ?? ""
                let sep = (isCJK(lastChar) && isCJK(firstChar)) ? "" : " "
                out += sep + piece
            }
            prev = piece
        }
        return out
    }

    private static func endsWithTerminalPunctuation(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespacesAndNewlines).last else {
            return false
        }
        return ".?!。？！".contains(last)
    }

    /// Primary-anchored time-overlap alignment matching Desktop & iOS `alignSecondaryCues`.
    public static func alignSecondaryCues(_ secondaryCues: [CaptionCue], to sentences: [Sentence]) -> [Sentence] {
        guard !sentences.isEmpty, !secondaryCues.isEmpty else { return sentences }
        var buckets = Array(repeating: [String](), count: sentences.count)

        for cue in secondaryCues {
            let text = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let cStart = cue.startMs
            let cEnd = max(cue.endMs, cue.startMs)

            if cEnd <= cStart {
                for idx in sentences.indices {
                    let s = sentences[idx]
                    if cStart >= s.startMs && cStart <= s.endMs {
                        buckets[idx].append(text)
                        break
                    }
                }
                continue
            }

            var bestIdx = -1
            var bestOverlap = 0
            var overlaps = Array(repeating: 0, count: sentences.count)

            for idx in sentences.indices {
                let s = sentences[idx]
                let ov = min(s.endMs, cEnd) - max(s.startMs, cStart)
                if ov > 0 {
                    overlaps[idx] = ov
                    if ov > bestOverlap {
                        bestOverlap = ov
                        bestIdx = idx
                    }
                }
            }

            guard bestIdx >= 0 else { continue }
            buckets[bestIdx].append(text)

            for idx in sentences.indices where idx != bestIdx {
                let ov = overlaps[idx]
                guard ov > 0 else { continue }
                let s = sentences[idx]
                let sDur = max(s.endMs - s.startMs, 1)
                if Double(ov) >= Double(sDur) * 0.4 && (ov >= 250 || sDur <= 500) {
                    buckets[idx].append(text)
                }
            }
        }

        return sentences.enumerated().map { idx, s in
            let joined = joinTextParts(buckets[idx])
            return Sentence(
                index: s.index,
                startMs: s.startMs,
                endMs: s.endMs,
                text: s.text,
                secondaryText: joined.isEmpty ? nil : joined,
                wordCount: s.wordCount,
                wpm: s.wpm,
                difficulty: s.difficulty
            )
        }
    }

    /// Segments caption cues into sentences according to `preset` and aligns optional secondary cues.
    public static func sentences(
        from cues: [CaptionCue],
        secondaryCues: [CaptionCue] = [],
        preset: SentenceLengthPreset = .short
    ) -> [Sentence] {
        let cleaned = cues.compactMap { cue -> CaptionCue? in
            let text = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return CaptionCue(startMs: cue.startMs, endMs: max(cue.endMs, cue.startMs), text: text)
        }
        guard !cleaned.isEmpty else { return [] }

        let grouped: [CaptionCue]
        switch preset {
        case .short:
            grouped = cleaned
        case .medium:
            grouped = mergeCues(cleaned, maxWords: 22, maxDurationMs: 8_000, maxGapMs: 800, breakOnPunctuation: true)
        case .long:
            grouped = mergeCues(cleaned, maxWords: 42, maxDurationMs: 15_000, maxGapMs: 1_500, breakOnPunctuation: false)
        }

        let built: [Sentence] = grouped.enumerated().map { idx, cue in
            let wc = countWords(cue.text)
            let durationMs = max(cue.endMs - cue.startMs, 1)
            let wpm = Double(wc) * 60_000.0 / Double(durationMs)
            return Sentence(
                index: idx,
                startMs: cue.startMs,
                endMs: cue.endMs,
                text: cue.text,
                wordCount: wc,
                wpm: Int(wpm.rounded()),
                difficulty: difficulty(fromWpm: wpm)
            )
        }

        return secondaryCues.isEmpty ? built : alignSecondaryCues(secondaryCues, to: built)
    }

    private static func mergeCues(
        _ cues: [CaptionCue],
        maxWords: Int,
        maxDurationMs: Int,
        maxGapMs: Int,
        breakOnPunctuation: Bool
    ) -> [CaptionCue] {
        var result: [CaptionCue] = []
        var bufferParts: [String] = []
        var bufferStartMs = 0
        var bufferEndMs = 0
        var bufferWords = 0

        func flush() {
            guard !bufferParts.isEmpty else { return }
            let joined = joinTextParts(bufferParts)
            if !joined.isEmpty {
                result.append(CaptionCue(startMs: bufferStartMs, endMs: bufferEndMs, text: joined))
            }
            bufferParts.removeAll(keepingCapacity: true)
            bufferWords = 0
        }

        for cue in cues {
            let words = countWords(cue.text)
            if bufferParts.isEmpty {
                bufferParts = [cue.text]
                bufferStartMs = cue.startMs
                bufferEndMs = cue.endMs
                bufferWords = words
                if breakOnPunctuation && endsWithTerminalPunctuation(cue.text) {
                    flush()
                }
                continue
            }

            let gap = cue.startMs - bufferEndMs
            let projectedDuration = cue.endMs - bufferStartMs
            let projectedWords = bufferWords + words

            if gap > maxGapMs || projectedDuration > maxDurationMs || projectedWords > maxWords {
                flush()
                bufferParts = [cue.text]
                bufferStartMs = cue.startMs
                bufferEndMs = cue.endMs
                bufferWords = words
            } else {
                bufferParts.append(cue.text)
                bufferEndMs = max(bufferEndMs, cue.endMs)
                bufferWords = projectedWords
            }

            if breakOnPunctuation && endsWithTerminalPunctuation(cue.text) {
                flush()
            }
        }
        flush()
        return result
    }

    /// Loads `captions.json` and optional `captions.secondary.json` from `DataPaths` or explicit entry paths.
    public static func loadLocalCaptions(
        for entry: LibraryEntry,
        paths: DataPaths,
        preset: SentenceLengthPreset = .short,
        fileManager: FileManager = .default
    ) -> LoadedLocalCaptions {
        let primaryURL = resolvedCaptionURL(
            explicitPath: entry.captionsPath,
            fallback: paths.captionsFile(videoId: entry.videoId),
            fileManager: fileManager
        )
        guard let primaryURL, let primaryData = try? Data(contentsOf: primaryURL) else {
            return LoadedLocalCaptions(videoId: entry.videoId, title: entry.title)
        }

        let primary = parseCaptionsPayload(primaryData, preset: preset)

        let secondaryURL = resolvedCaptionURL(
            explicitPath: entry.secondaryCaptionsPath,
            fallback: paths.secondaryCaptionsFile(videoId: entry.videoId),
            fileManager: fileManager
        )
        let secondary: LoadedLocalCaptions? = secondaryURL.flatMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return parseCaptionsPayload(data, preset: .short)
        }

        let secondaryCues = secondary?.cues ?? []
        let primaryCues = primary.cues
        let builtSentences: [Sentence]
        if !primaryCues.isEmpty {
            builtSentences = sentences(from: primaryCues, secondaryCues: secondaryCues, preset: preset)
        } else {
            builtSentences = secondaryCues.isEmpty
                ? primary.sentences
                : alignSecondaryCues(secondaryCues, to: primary.sentences)
        }

        return LoadedLocalCaptions(
            videoId: primary.videoId ?? entry.videoId,
            title: primary.title ?? entry.title,
            track: primary.track,
            secondaryTrack: secondary?.track,
            cues: primaryCues,
            secondaryCues: secondaryCues,
            sentences: builtSentences
        )
    }

    private static func resolvedCaptionURL(
        explicitPath: String?,
        fallback: URL,
        fileManager: FileManager
    ) -> URL? {
        if let explicitPath, !explicitPath.isEmpty, fileManager.fileExists(atPath: explicitPath) {
            return URL(fileURLWithPath: explicitPath)
        }
        if fileManager.fileExists(atPath: fallback.path) {
            return fallback
        }
        return nil
    }

    public static func parseCaptionsPayload(
        _ data: Data,
        preset: SentenceLengthPreset = .short
    ) -> LoadedLocalCaptions {
        struct LooseFileSentence: Decodable {
            let startMs: Int
            let endMs: Int
            let text: String
        }
        struct RawPayload: Decodable {
            let videoId: String?
            let title: String?
            let track: LocalCaptionTrack?
            let cues: [CaptionCue]?
            let sentences: [LooseFileSentence]?
        }
        guard let decoded = try? JSONDecoder().decode(RawPayload.self, from: data) else {
            return LoadedLocalCaptions()
        }
        let cues = (decoded.cues ?? []).filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let sourceCues: [CaptionCue]
        if !cues.isEmpty {
            sourceCues = cues
        } else {
            sourceCues = (decoded.sentences ?? []).map {
                CaptionCue(startMs: $0.startMs, endMs: $0.endMs, text: $0.text)
            }
        }
        let builtSentences = sentences(from: sourceCues, preset: preset)
        return LoadedLocalCaptions(
            videoId: decoded.videoId,
            title: decoded.title,
            track: decoded.track,
            cues: sourceCues,
            sentences: builtSentences
        )
    }

    public static func findSentenceIndexAtTime(_ sentences: [Sentence], currentTimeSec: Double) -> Int {
        guard !sentences.isEmpty else { return 0 }
        let currentMs = currentTimeSec * 1000.0
        for idx in stride(from: sentences.count - 1, through: 0, by: -1) {
            let s = sentences[idx]
            if currentMs >= Double(s.startMs) && currentMs <= Double(s.endMs) {
                return idx
            }
        }
        for idx in stride(from: sentences.count - 1, through: 0, by: -1) {
            if currentMs >= Double(sentences[idx].startMs) {
                return idx
            }
        }
        return 0
    }

    public static func activeSubtitle(
        in sentences: [Sentence],
        at currentTimeSec: Double
    ) -> (primary: String, secondary: String?)? {
        guard !sentences.isEmpty, currentTimeSec.isFinite, currentTimeSec >= 0 else { return nil }
        let currentMs = currentTimeSec * 1000.0
        for sentence in sentences.reversed() {
            if currentMs >= Double(sentence.startMs) && currentMs <= Double(sentence.endMs) {
                let trimmed = sentence.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let sec = sentence.secondaryText?.trimmingCharacters(in: .whitespacesAndNewlines)
                return (trimmed, (sec?.isEmpty == false) ? sec : nil)
            }
        }
        return nil
    }

    public static func displaySentenceText(_ text: String, isMasked: Bool, isRevealed: Bool) -> String {
        if !isMasked || isRevealed {
            return text
        }
        return String(text.map { $0.isWhitespace ? $0 : "•" })
    }

    public static func evaluatePlaybackProgress(
        currentTimeSec: Double,
        sentences: [Sentence],
        paused: Bool,
        sentencePause: Bool,
        loopSentence: Bool = false,
        clipEndMs: Int?,
        activeIndex: Int
    ) -> ProgressEvaluation {
        guard !sentences.isEmpty, !paused else { return .none() }
        let slackMs = 40.0
        func clipEnded(_ endMs: Int) -> Bool {
            currentTimeSec * 1000.0 >= Double(endMs) - slackMs
        }

        if loopSentence {
            let clampedIdx = max(0, min(sentences.count - 1, activeIndex))
            let targetEnd = clipEndMs ?? sentences[clampedIdx].endMs
            if clipEnded(targetEnd) {
                return .loop(sentenceIndex: clampedIdx)
            }
            return .none(newClipEndMs: targetEnd, shouldUpdateClipEnd: clipEndMs == nil)
        }

        if !sentencePause {
            if let last = sentences.last, clipEnded(last.endMs) {
                return .pause(clearClipEnd: true)
            }
            let idx = findSentenceIndexAtTime(sentences, currentTimeSec: currentTimeSec)
            if idx != activeIndex {
                return .advance(activeIndex: idx)
            }
            return .none()
        }

        if let clipEndMs {
            if clipEnded(clipEndMs) {
                return .pause(clearClipEnd: false)
            }
            return .none()
        }

        let idx = findSentenceIndexAtTime(sentences, currentTimeSec: currentTimeSec)
        let endMs = sentences[idx].endMs
        if idx != activeIndex {
            return .advance(activeIndex: idx, newClipEndMs: endMs, shouldUpdateClipEnd: true)
        }
        return .none(newClipEndMs: endMs, shouldUpdateClipEnd: true)
    }

    public static func formatTime(_ ms: Int) -> String {
        let totalSeconds = max(0, ms / 1000)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    public static func formatTime(seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        return formatTime(Int(seconds * 1000.0))
    }

    public static func formatTimeRange(startMs: Int, endMs: Int) -> String {
        "\(formatTime(startMs)) - \(formatTime(endMs))"
    }
}
