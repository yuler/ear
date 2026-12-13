import AVFoundation
import AVKit
import SwiftUI

struct InlineAVPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var videoGravity: AVLayerVideoGravity = .resizeAspectFill
    var allowsPiP: Bool = true
    var pipController: PlayerPiPController? = nil
    var pipSurface: PlayerPiPSurface = .inlineStage
    var onReadyForDisplayChange: ((Bool) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.isUserInteractionEnabled = false
        view.playerLayer.player = player
        view.playerLayer.videoGravity = videoGravity
        context.coordinator.pipController = pipController
        context.coordinator.onReadyForDisplayChange = onReadyForDisplayChange
        context.coordinator.observeReadiness(of: view.playerLayer)
        pipController?.attach(to: view.playerLayer, enabled: allowsPiP, surface: pipSurface)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        if uiView.playerLayer.videoGravity != videoGravity {
            uiView.playerLayer.videoGravity = videoGravity
        }
        context.coordinator.pipController = pipController
        context.coordinator.onReadyForDisplayChange = onReadyForDisplayChange
        pipController?.attach(to: uiView.playerLayer, enabled: allowsPiP, surface: pipSurface)
    }

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: Coordinator) {
        coordinator.stopObservingReadiness()
        // Hand the shared PiP attachment back to the next live surface (e.g. fullscreen -> inline stage)
        // directly from UIKit teardown, so it does not depend on another SwiftUI update pass.
        coordinator.pipController?.detach(from: uiView.playerLayer)
    }

    final class Coordinator {
        weak var pipController: PlayerPiPController?
        var onReadyForDisplayChange: ((Bool) -> Void)?
        private var readyObservation: NSKeyValueObservation?
        private var lastReportedReady: Bool?

        func observeReadiness(of playerLayer: AVPlayerLayer) {
            readyObservation?.invalidate()
            lastReportedReady = nil
            readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                let ready = layer.isReadyForDisplay
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.lastReportedReady != ready else { return }
                    self.lastReportedReady = ready
                    self.onReadyForDisplayChange?(ready)
                }
            }
        }

        func stopObservingReadiness() {
            readyObservation?.invalidate()
            readyObservation = nil
        }
    }

    final class PlayerContainerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            nil
        }
    }
}

struct NoteEditorSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let sentence: Sentence
    let initialText: String
    let copy: AppCopy
    let onSave: (String) -> Void

    @State private var draft: String
    @FocusState private var isFocused: Bool

    init(sentence: Sentence, initialText: String, copy: AppCopy, onSave: @escaping (String) -> Void) {
        self.sentence = sentence
        self.initialText = initialText
        self.copy = copy
        self.onSave = onSave
        self._draft = State(initialValue: initialText)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("#\(sentence.index + 1) · \(CaptionPlayback.formatTimeRange(startMs: sentence.startMs, endMs: sentence.endMs))")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(sentence.text)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                TextEditor(text: $draft)
                    .focused($isFocused)
                    .font(.body)
                    .padding(10)
                    .scrollContentBackground(.hidden)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .topLeading) {
                        if draft.isEmpty {
                            Text(copy.notePlaceholder)
                                .font(.body)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 15)
                                .padding(.vertical, 18)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal, 16)

                if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(role: .destructive) {
                        draft = ""
                        onSave("")
                        dismiss()
                    } label: {
                        Label(copy.clearNote, systemImage: "trash")
                            .font(.subheadline)
                    }
                    .padding(.horizontal, 16)
                }

                Spacer(minLength: 0)
            }
            .padding(.bottom, 12)
            .navigationTitle(copy.editNote)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.save) {
                        onSave(draft.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                isFocused = true
            }
        }
        .presentationDetents([.medium])
    }
}

struct VideoInfoSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let item: MirrorItemView
    let captionTrack: CaptionTrackInfo?
    let mediaURL: URL?
    let copy: AppCopy

    private var subtitleDisplay: String? {
        if let track = captionTrack, !track.name.isEmpty {
            let suffix = track.isAuto ? " (\(copy.autoGenerated))" : ""
            return track.lang.isEmpty ? "\(track.name)\(suffix)" : "\(track.name) [\(track.lang)]\(suffix)"
        }
        if let label = item.subtitleLabel, !label.isEmpty {
            let suffix = item.subtitleIsAuto == true ? " (\(copy.autoGenerated))" : ""
            return "\(label)\(suffix)"
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            List {
                LabeledContent(copy.infoTitle, value: item.title)
                LabeledContent(copy.infoVideoId, value: item.videoId)
                if let site = item.site, !site.isEmpty {
                    LabeledContent(copy.site, value: site)
                }
                if let w = item.videoWidth, let h = item.videoHeight, w > 0, h > 0 {
                    LabeledContent(copy.resolution, value: "\(w) × \(h)")
                }
                if let quality = item.quality, !quality.isEmpty {
                    LabeledContent(copy.quality, value: quality)
                }
                if let subtitleDisplay {
                    LabeledContent(copy.subtitleTrack, value: subtitleDisplay)
                }
                LabeledContent(copy.infoFormat, value: "\(item.mediaExt.uppercased()) · \(item.mimeType)")
                LabeledContent(copy.infoSize, value: formatBytes(item.sizeBytes))
                if let durationMs = item.durationMs {
                    LabeledContent(copy.infoDuration, value: CaptionPlayback.formatTime(durationMs))
                }
                if let sha = item.contentSha256 {
                    LabeledContent(copy.infoSha256, value: String(sha.prefix(16)) + "...")
                }
                if let mediaURL {
                    LabeledContent(copy.infoLocalFile, value: mediaURL.lastPathComponent)
                }
            }
            .navigationTitle(copy.videoInfo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.close) { dismiss() }
                }
            }
        }
    }
}

struct RawSubtitlesSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let cues: [CaptionCue]
    let sentences: [Sentence]
    let copy: AppCopy

    var body: some View {
        NavigationStack {
            List {
                if !cues.isEmpty {
                    ForEach(cues) { cue in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CaptionPlayback.formatTimeRange(startMs: cue.startMs, endMs: cue.endMs))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(cue.text)
                                .font(.subheadline)
                        }
                    }
                } else {
                    ForEach(sentences) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CaptionPlayback.formatTimeRange(startMs: s.startMs, endMs: s.endMs))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(s.text)
                                .font(.subheadline)
                        }
                    }
                }
            }
            .navigationTitle(copy.rawSubtitles)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.close) { dismiss() }
                }
            }
        }
    }
}
