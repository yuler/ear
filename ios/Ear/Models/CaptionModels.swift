import Foundation

public struct CaptionCue: Codable, Equatable, Sendable, Identifiable {
    public let startMs: Int
    public let endMs: Int
    public let text: String

    public var id: String { "\(startMs)-\(endMs)-\(text.prefix(16))" }

    public init(startMs: Int, endMs: Int, text: String) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
    }
}

public enum SentenceDifficulty: String, Codable, Equatable, Sendable {
    case easy = "i-1"
    case optimal = "i+1"
    case hard = "Hard"
}

public struct Sentence: Codable, Equatable, Sendable, Identifiable {
    public let index: Int
    public let startMs: Int
    public let endMs: Int
    public let text: String
    public let secondaryText: String?
    public let wordCount: Int
    public let wpm: Int
    public let difficulty: SentenceDifficulty

    public var id: Int { index }

    public init(
        index: Int,
        startMs: Int,
        endMs: Int,
        text: String,
        secondaryText: String? = nil,
        wordCount: Int,
        wpm: Int,
        difficulty: SentenceDifficulty
    ) {
        self.index = index
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
        self.secondaryText = secondaryText
        self.wordCount = wordCount
        self.wpm = wpm
        self.difficulty = difficulty
    }
}

public enum PlaybackRate: Double, CaseIterable, Sendable, Identifiable {
    case x0_8 = 0.8
    case x1_0 = 1.0
    case x1_2 = 1.2
    case x1_5 = 1.5
    case x2_0 = 2.0

    public var id: Double { rawValue }

    public var label: String {
        rawValue == floor(rawValue) ? "\(Int(rawValue))x" : "\(rawValue)x"
    }

    public func next() -> PlaybackRate {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .x1_0 }
        return all[(idx + 1) % all.count]
    }
}

public enum ProgressEvaluation: Equatable, Sendable {
    case none(newClipEndMs: Int? = nil, shouldUpdateClipEnd: Bool = false)
    case pause(clearClipEnd: Bool = false)
    case advance(activeIndex: Int, newClipEndMs: Int? = nil, shouldUpdateClipEnd: Bool = false)
}

public struct CaptionTrackInfo: Codable, Equatable, Sendable {
    public let lang: String
    public let name: String
    public let isAuto: Bool

    public init(lang: String, name: String, isAuto: Bool = false) {
        self.lang = lang
        self.name = name
        self.isAuto = isAuto
    }

    private enum CodingKeys: String, CodingKey {
        case lang
        case languageCode
        case name
        case label
        case isAuto
        case kind
        case vssId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let lang = try c.decodeIfPresent(String.self, forKey: .languageCode)
            ?? c.decodeIfPresent(String.self, forKey: .lang)
            ?? ""
        let name = try c.decodeIfPresent(String.self, forKey: .name)
            ?? c.decodeIfPresent(String.self, forKey: .label)
            ?? lang
        let explicitAuto = try c.decodeIfPresent(Bool.self, forKey: .isAuto)
        let kind = try c.decodeIfPresent(String.self, forKey: .kind)
        let vssId = try c.decodeIfPresent(String.self, forKey: .vssId)
        let derivedAuto = (kind == "asr") || (vssId?.hasPrefix("a.") == true)
        self.lang = lang
        self.name = name
        self.isAuto = explicitAuto ?? derivedAuto
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(lang, forKey: .languageCode)
        try c.encode(name, forKey: .name)
        try c.encode(isAuto, forKey: .isAuto)
    }
}

public struct LoadedLocalCaptions: Equatable, Sendable {
    public let videoId: String?
    public let title: String?
    public let track: CaptionTrackInfo?
    public let secondaryTrack: CaptionTrackInfo?
    public let cues: [CaptionCue]
    public let secondaryCues: [CaptionCue]
    public let sentences: [Sentence]

    public init(
        videoId: String? = nil,
        title: String? = nil,
        track: CaptionTrackInfo? = nil,
        secondaryTrack: CaptionTrackInfo? = nil,
        cues: [CaptionCue] = [],
        secondaryCues: [CaptionCue] = [],
        sentences: [Sentence] = []
    ) {
        self.videoId = videoId
        self.title = title
        self.track = track
        self.secondaryTrack = secondaryTrack
        self.cues = cues
        self.secondaryCues = secondaryCues
        self.sentences = sentences
    }
}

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

    private static func joinSecondaryParts(_ parts: [String]) -> String {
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

    /// Primary-anchored time-overlap alignment matching Desktop `alignSecondaryCuesToSentences`.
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
            let joined = joinSecondaryParts(buckets[idx])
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

    /// Map raw caption cues 1:1 into player sentences without merging, splitting, or padding.
    public static func sentences(from cues: [CaptionCue], secondaryCues: [CaptionCue] = []) -> [Sentence] {
        var result: [Sentence] = []
        result.reserveCapacity(cues.count)
        for cue in cues {
            let text = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let wc = countWords(text)
            let durationMs = max(cue.endMs - cue.startMs, 1)
            let wpm = Double(wc) * 60_000.0 / Double(durationMs)
            result.append(Sentence(
                index: result.count,
                startMs: cue.startMs,
                endMs: cue.endMs,
                text: text,
                wordCount: wc,
                wpm: Int(wpm.rounded()),
                difficulty: difficulty(fromWpm: wpm)
            ))
        }
        return secondaryCues.isEmpty ? result : alignSecondaryCues(secondaryCues, to: result)
    }

    public static func parseCaptionsPayload(_ data: Data) -> LoadedLocalCaptions {
        struct LooseFileSentence: Decodable {
            let startMs: Int
            let endMs: Int
            let text: String
        }
        struct RawPayload: Decodable {
            let videoId: String?
            let title: String?
            let track: CaptionTrackInfo?
            let cues: [CaptionCue]?
            let sentences: [LooseFileSentence]?
        }
        guard let decoded = try? JSONDecoder().decode(RawPayload.self, from: data) else {
            return LoadedLocalCaptions()
        }
        let cues = (decoded.cues ?? []).filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let builtSentences: [Sentence]
        if !cues.isEmpty {
            builtSentences = sentences(from: cues)
        } else {
            let fallbackCues = (decoded.sentences ?? []).map {
                CaptionCue(startMs: $0.startMs, endMs: $0.endMs, text: $0.text)
            }
            builtSentences = sentences(from: fallbackCues)
        }
        return LoadedLocalCaptions(
            videoId: decoded.videoId,
            title: decoded.title,
            track: decoded.track,
            cues: cues,
            sentences: builtSentences
        )
    }

    public static func findSentenceIndexAtTime(_ sentences: [Sentence], currentTimeSec: Double) -> Int {
        guard !sentences.isEmpty else { return 0 }
        let currentMs = currentTimeSec * 1000.0
        // Iterate from the end so touching/overlapping cues (prev.endMs >= next.startMs)
        // resolve to the newly started sentence rather than snapping back to the previous one.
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

    /// Returns the trimmed primary (and optional secondary) subtitle text active at `currentTimeSec`,
    /// or `nil` during silence gaps outside any sentence's `[startMs, endMs]` window.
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

    /// Returns the trimmed sentence text active at `currentTimeSec`, or `nil` during silence gaps
    /// outside any sentence's `[startMs, endMs]` window.
    public static func activeSubtitleText(in sentences: [Sentence], at currentTimeSec: Double) -> String? {
        activeSubtitle(in: sentences, at: currentTimeSec)?.primary
    }

    /// Returns whether playback is considered at the end (triggers Replay UI state).
    public static func isPlaybackAtEnd(
        currentTimeSec: Double,
        durationSec: Double,
        isPlaying: Bool,
        reachedEndNotification: Bool = false
    ) -> Bool {
        guard !isPlaying, durationSec > 0 else { return false }
        if reachedEndNotification { return true }
        return currentTimeSec >= durationSec - 0.15
    }

    public static func evaluatePlaybackProgress(
        currentTimeSec: Double,
        sentences: [Sentence],
        paused: Bool,
        sentencePause: Bool,
        clipEndMs: Int?,
        activeIndex: Int
    ) -> ProgressEvaluation {
        guard !sentences.isEmpty, !paused else { return .none() }
        let slackMs = 40.0
        func clipEnded(_ endMs: Int) -> Bool {
            currentTimeSec * 1000.0 >= Double(endMs) - slackMs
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

    public static func formatTimeRange(startMs: Int, endMs: Int) -> String {
        "\(formatTime(startMs)) - \(formatTime(endMs))"
    }
}
