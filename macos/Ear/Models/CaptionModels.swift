import Foundation

// Segmentation, alignment, and playback progress algorithms live in `macos/Ear/Models/CaptionPlayback.swift`.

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

public enum SentenceLengthPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case short
    case medium
    case long

    public var id: String { rawValue }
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
    case x0_5 = 0.5
    case x0_75 = 0.75
    case x0_8 = 0.8
    case x1_0 = 1.0
    case x1_2 = 1.2
    case x1_5 = 1.5
    case x1_75 = 1.75
    case x2_0 = 2.0

    public var id: Double { rawValue }

    public var label: String {
        if rawValue == floor(rawValue) {
            return "\(Int(rawValue)).0x"
        }
        return "\(rawValue)x"
    }

    public func next() -> PlaybackRate {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .x1_0 }
        return all[(idx + 1) % all.count]
    }

    public func stepped(by delta: Int) -> PlaybackRate {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .x1_0 }
        let target = max(0, min(all.count - 1, idx + delta))
        return all[target]
    }
}

public enum ProgressEvaluation: Equatable, Sendable {
    case none(newClipEndMs: Int? = nil, shouldUpdateClipEnd: Bool = false)
    case pause(clearClipEnd: Bool = false)
    case loop(sentenceIndex: Int)
    case advance(activeIndex: Int, newClipEndMs: Int? = nil, shouldUpdateClipEnd: Bool = false)
}

public struct LocalCaptionTrack: Codable, Equatable, Sendable {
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
    public let track: LocalCaptionTrack?
    public let secondaryTrack: LocalCaptionTrack?
    public let cues: [CaptionCue]
    public let secondaryCues: [CaptionCue]
    public let sentences: [Sentence]

    public init(
        videoId: String? = nil,
        title: String? = nil,
        track: LocalCaptionTrack? = nil,
        secondaryTrack: LocalCaptionTrack? = nil,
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
