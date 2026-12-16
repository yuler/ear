import AppKit
import SwiftUI

/// Placeholder detail view for PR 2 — replaced by the Intensive Listening Player in PR 3.
struct VideoDetailPlaceholderView: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: LibraryEntry
    let posterURL: URL?
    let mediaURL: URL?
    let onBack: () -> Void

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Button(action: onBack) {
                        Label(String(localized: "action.back_to_library"), systemImage: "chevron.left")
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                }

                PosterThumbnailView(url: posterURL, cornerRadius: 12)
                    .frame(maxWidth: 640)

                VStack(alignment: .leading, spacing: 8) {
                    Text(entry.title)
                        .font(.title2.weight(.semibold))

                    HStack(spacing: 10) {
                        if let duration = entry.formattedDuration {
                            Label(duration, systemImage: "clock")
                        }
                        if let quality = entry.quality, !quality.isEmpty {
                            Label(quality, systemImage: "film")
                        }
                        if let size = entry.formattedSize {
                            Label(size, systemImage: "internaldrive")
                        }
                        if let subtitle = entry.subtitleLabel, !subtitle.isEmpty {
                            Label(subtitle, systemImage: "captions.bubble")
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    if let mediaURL {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([mediaURL])
                        } label: {
                            Label(String(localized: "action.reveal_in_finder"), systemImage: "folder")
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(entry.url, forType: .string)
                    } label: {
                        Label(String(localized: "action.copy_url"), systemImage: "link")
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 10) {
                    Image(systemName: "waveform.and.magnifyingglass")
                        .foregroundStyle(theme.brand)
                    Text(String(localized: "detail.player_coming_soon"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: 640, alignment: .leading)
                .background(theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(theme.line, lineWidth: 1)
                )
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.groupedGround)
    }
}
