import SwiftUI
import UIKit

struct VideoSeekBar: View {
    let playbackTime: PlaybackTimeState
    let durationSec: Double
    let sentences: [Sentence]
    let showSentencePreview: Bool
    let brandColor: Color
    let onSeek: (Double) -> Void
    var onScrubbingChanged: (Bool) -> Void = { _ in }

    @GestureState private var isDragGestureActive = false
    @State private var isDragging = false
    @State private var dragRatio: Double = 0
    @State private var lastSentenceIndex: Int?

    var body: some View {
        GeometryReader { geo in
            let dur = max(0.1, durationSec)
            let liveRatio = min(1, max(0, playbackTime.currentTimeSec / dur))
            let ratio = isDragging ? dragRatio : liveRatio
            let width = max(1, geo.size.width)
            let thumbSize: CGFloat = isDragging ? 15 : 11
            let trackHeight: CGFloat = isDragging ? 5 : 3.5
            let thumbX = max(0, min(width - thumbSize, width * ratio - thumbSize * 0.5))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.28))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(brandColor)
                    .frame(width: max(0, width * ratio), height: trackHeight)

                Circle()
                    .fill(brandColor)
                    .overlay(Circle().stroke(.white.opacity(0.95), lineWidth: 1.5))
                    .frame(width: thumbSize, height: thumbSize)
                    .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1)
                    .offset(x: thumbX)
            }
            .frame(height: 22)
            .overlay(alignment: .topLeading) {
                if isDragging {
                    scrubPreviewBubble(ratio: ratio, duration: dur, trackWidth: width)
                        .offset(y: -48)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
            .animation(.easeOut(duration: 0.12), value: isDragging)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .updating($isDragGestureActive) { _, state, _ in
                        state = true
                    }
                    .onChanged { value in
                        let started = !isDragging
                        isDragging = true
                        let r = min(1, max(0, Double(value.location.x / width)))
                        dragRatio = r
                        let targetSec = r * dur
                        if started {
                            onScrubbingChanged(true)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            lastSentenceIndex = CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: targetSec)
                        } else if !sentences.isEmpty {
                            let idx = CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: targetSec)
                            if idx != lastSentenceIndex {
                                lastSentenceIndex = idx
                                UISelectionFeedbackGenerator().selectionChanged()
                            }
                        }
                        onSeek(targetSec)
                    }
                    .onEnded { value in
                        let r = min(1, max(0, Double(value.location.x / width)))
                        isDragging = false
                        lastSentenceIndex = nil
                        onSeek(r * dur)
                        onScrubbingChanged(false)
                    }
            )
        }
        .frame(height: 22)
        .onChange(of: isDragGestureActive) { _, active in
            if !active && isDragging {
                isDragging = false
                lastSentenceIndex = nil
                onScrubbingChanged(false)
            }
        }
    }

    @ViewBuilder
    private func scrubPreviewBubble(ratio: Double, duration: Double, trackWidth: CGFloat) -> some View {
        let targetSec = ratio * duration
        let timeText = CaptionPlayback.formatTime(Int(max(0, targetSec) * 1000))
        let previewSentence: String? = {
            guard showSentencePreview, !sentences.isEmpty else { return nil }
            let idx = CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: targetSec)
            guard idx >= 0, idx < sentences.count else { return nil }
            let text = sentences[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }()

        let bubbleMaxWidth: CGFloat = previewSentence != nil ? min(220, max(120, trackWidth * 0.72)) : 74
        let centerX = trackWidth * ratio
        let clampedX = max(bubbleMaxWidth * 0.5, min(trackWidth - bubbleMaxWidth * 0.5, centerX))

        VStack(spacing: 2) {
            Text(timeText)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white)

            if let previewSentence {
                Text(previewSentence)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: bubbleMaxWidth)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.white.opacity(0.16), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        .position(x: clampedX, y: 18)
    }
}
