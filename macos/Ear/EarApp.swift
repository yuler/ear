import SwiftUI

@main
struct EarApp: App {
    @State private var lastOpenedURL: URL?

    var body: some Scene {
        WindowGroup {
            ShellRootView(lastOpenedURL: lastOpenedURL)
                .frame(minWidth: 720, minHeight: 480)
                .onOpenURL { url in
                    lastOpenedURL = url
                }
        }
        .defaultSize(width: 1080, height: 720)
    }
}

private struct ShellRootView: View {
    @Environment(\.colorScheme) private var colorScheme
    let lastOpenedURL: URL?

    private let paths = DataPaths.current()
    private let cliPath = EarCLIRunner.locateBinary()?.path

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(spacing: 16) {
            Image(systemName: "ear.badge.waveform")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(theme.brand)

            Text(String(localized: "shell.title"))
                .font(.title2.weight(.semibold))

            Text(String(localized: "shell.subtitle"))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                LabeledContent(String(localized: "shell.data_dir"), value: paths.libraryRoot.path)
                LabeledContent(
                    String(localized: "shell.cli_binary"),
                    value: cliPath ?? String(localized: "shell.cli_missing")
                )
                if let lastOpenedURL {
                    LabeledContent("URL", value: lastOpenedURL.absoluteString)
                }
            }
            .font(.callout.monospaced())
            .padding(14)
            .background(theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.line, lineWidth: 1)
            )
            .frame(maxWidth: 640)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.groupedGround)
    }
}
