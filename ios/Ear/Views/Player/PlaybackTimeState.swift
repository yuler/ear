import Foundation
import Observation

/// Isolates high-frequency playback time ticks (~12.5 Hz) from the main VideoDetailView
/// hierarchy so TranscriptStreamView and layout containers do not re-diff on every frame.
@Observable
@MainActor
final class PlaybackTimeState {
    /// Current playback head in seconds. Read only by seek bars, time labels, and progress hairlines.
    var currentTimeSec: Double = 0
    /// Currently spoken word index within the active sentence (-1 when none).
    /// Changes only when advancing between words (~2-3 Hz), avoiding 12.5 Hz WordFlowLayout passes.
    var spokenWordIndex: Int = -1
    /// Progress fraction (0...1) within the active sentence.
    var sentenceProgress: Double = 0

    func update(
        timeSec: Double,
        activeSentence: Sentence?,
        tokens: [String]
    ) {
        currentTimeSec = timeSec
        guard let sentence = activeSentence, !tokens.isEmpty else {
            if spokenWordIndex != -1 { spokenWordIndex = -1 }
            if sentenceProgress != 0 { sentenceProgress = 0 }
            return
        }
        let spoken = SubtitleStudioHelpers.computeSpokenWordProgress(
            sentence: sentence,
            currentTimeSec: timeSec,
            tokens: tokens
        )
        if spokenWordIndex != spoken.spokenIndex {
            spokenWordIndex = spoken.spokenIndex
        }
        if abs(sentenceProgress - spoken.progress) > 0.002 {
            sentenceProgress = spoken.progress
        }
    }
}
