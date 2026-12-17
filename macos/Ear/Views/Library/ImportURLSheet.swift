import SwiftUI

struct ImportURLSheet: View {
    @Environment(\.dismiss) private var dismiss
    let downloadManager: DownloadManager
    let settings: AppSettings
    var onDownloadStarted: ((String) -> Void)? = nil

    @State private var urlText: String
    @State private var selectedQuality: String
    @State private var selectedCaptionTrack: String = ""
    @State private var parsed: ParsedVideoPayload?
    @State private var isParsing = false
    @State private var parseStatus: String = ""
    @State private var parseError: String?

    init(
        initialURL: String = "",
        downloadManager: DownloadManager,
        settings: AppSettings,
        onDownloadStarted: ((String) -> Void)? = nil
    ) {
        self.downloadManager = downloadManager
        self.settings = settings
        self.onDownloadStarted = onDownloadStarted
        self._urlText = State(initialValue: initialURL)
        self._selectedQuality = State(initialValue: settings.defaultQuality.rawValue)
    }

    private var extractedVideoId: String? {
        YouTubeURLParser.extractVideoId(from: urlText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "import.title"))
                .font(.title3.weight(.semibold))

            HStack(spacing: 8) {
                TextField(String(localized: "import.placeholder"), text: $urlText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        if extractedVideoId != nil {
                            startInspect()
                        }
                    }

                Button(String(localized: "import.inspect")) {
                    startInspect()
                }
                .disabled(extractedVideoId == nil || isParsing)
            }

            if isParsing {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(parseStatus.isEmpty ? String(localized: "import.inspecting") : parseStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let parseError {
                Text(parseError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if let parsed {
                HStack(alignment: .top, spacing: 12) {
                    PosterThumbnailView(url: URL(string: parsed.thumbnailUrl), cornerRadius: 8)
                        .frame(width: 128, height: 72)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(parsed.title)
                            .font(.headline)
                            .lineLimit(2)
                        HStack(spacing: 8) {
                            if let author = parsed.author, !author.isEmpty {
                                Text(author)
                            }
                            if let durationMs = parsed.durationMs {
                                Text(MediaFormatters.formatDuration(ms: durationMs))
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Form {
                Picker(String(localized: "import.quality"), selection: $selectedQuality) {
                    if let parsed, !parsed.qualities.isEmpty {
                        ForEach(parsed.qualities) { option in
                            Text(qualityOptionTitle(option)).tag(option.id)
                        }
                    } else {
                        ForEach(VideoQualityPreset.allCases) { preset in
                            Text(preset.label).tag(preset.rawValue)
                        }
                    }
                }

                if let parsed, !parsed.captionTracks.isEmpty {
                    Picker(String(localized: "import.subtitles"), selection: $selectedCaptionTrack) {
                        Text(String(localized: "import.subtitles_auto")).tag("")
                        ForEach(parsed.captionTracks) { track in
                            Text(track.displayLabel).tag(track.trackId)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(maxHeight: 160)

            HStack {
                Spacer()
                Button(String(localized: "action.cancel"), role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(String(localized: "action.download")) {
                    if let videoId = extractedVideoId {
                        onDownloadStarted?(videoId)
                    }
                    downloadManager.startDownload(
                        urlOrId: urlText,
                        title: parsed?.title,
                        thumbnailUrl: parsed?.thumbnailUrl,
                        qualityId: selectedQuality,
                        captionTrack: selectedCaptionTrack.isEmpty ? nil : selectedCaptionTrack
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(extractedVideoId == nil)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            if extractedVideoId != nil && parsed == nil {
                startInspect()
            }
        }
    }

    private func startInspect() {
        guard extractedVideoId != nil else { return }
        isParsing = true
        parseError = nil
        parseStatus = String(localized: "import.inspecting")

        let target = urlText
        Task {
            do {
                let result = try await downloadManager.parse(urlOrId: target) { message, _ in
                    Task { @MainActor in
                        parseStatus = message
                    }
                }
                parsed = result
                if !result.qualities.contains(where: { $0.id == selectedQuality }),
                   let first = result.qualities.first {
                    selectedQuality = first.id
                }
            } catch {
                parseError = error.localizedDescription
            }
            isParsing = false
        }
    }

    private func qualityOptionTitle(_ option: VideoQualityOption) -> String {
        if let size = option.sizeBytes, size > 0 {
            return "\(option.label) · \(MediaFormatters.formatBytes(size))"
        }
        return option.label
    }
}
