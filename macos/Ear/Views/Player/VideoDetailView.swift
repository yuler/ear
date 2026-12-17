import AppKit
import SwiftUI

/// Intensive listening player view: top header bar + resizable VideoStageView and SubtitleStudioView.
struct VideoDetailView: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: LibraryEntry
    let posterURL: URL?
    let mediaURL: URL?
    let paths: DataPaths
    let settings: AppSettings
    let onBack: () -> Void

    @State private var controller = PlayerController()
    @State private var blockerRect: SubtitleBlockerRect = .defaultRect
    @FocusState private var isPlayerFocused: Bool

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(spacing: 0) {
            headerBar(theme: theme)

            HSplitView {
                VideoStageView(
                    controller: controller,
                    blockerRect: $blockerRect,
                    onCommitBlockerRect: { rect in
                        settings.setBlockerRect(rect, for: entry.videoId)
                    },
                    onResetBlockerRect: {
                        settings.resetBlockerRect(for: entry.videoId)
                        blockerRect = settings.blockerRect(for: entry.videoId)
                    }
                )
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)

                if controller.showSubtitlesPanel {
                    SubtitleStudioView(controller: controller)
                        .frame(minWidth: 300, idealWidth: 380, maxWidth: 560, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.ground)
        .focusable()
        .focusEffectDisabled()
        .focused($isPlayerFocused)
        .onKeyPress { press in
            handleKeyPress(press)
        }
        .onAppear {
            blockerRect = settings.blockerRect(for: entry.videoId)
            controller.load(
                entry: entry,
                mediaURL: mediaURL,
                posterURL: posterURL,
                paths: paths,
                settings: settings
            )
            isPlayerFocused = true
        }
        .onChange(of: entry.videoId) { _, _ in
            blockerRect = settings.blockerRect(for: entry.videoId)
            controller.load(
                entry: entry,
                mediaURL: mediaURL,
                posterURL: posterURL,
                paths: paths,
                settings: settings
            )
        }
        .onDisappear {
            controller.teardown()
        }
    }

    private func headerBar(theme: EarTheme) -> some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                Label(String(localized: "action.back_to_library"), systemImage: "chevron.left")
            }
            .buttonStyle(.borderless)

            Divider().frame(height: 16)

            Text(entry.title)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            if !controller.isAudioOnly {
                Button {
                    controller.toggleBlocker()
                } label: {
                    Label(
                        String(localized: "player.blocker.toggle"),
                        systemImage: controller.blockerEnabled ? "rectangle.fill" : "rectangle.dashed"
                    )
                }
                .buttonStyle(.bordered)
                .tint(controller.blockerEnabled ? theme.brand : nil)
                .help(String(localized: "player.blocker.toggle"))
            }

            Button {
                controller.toggleSubtitlesPanel()
            } label: {
                Label(
                    String(localized: "player.toggle_studio"),
                    systemImage: "sidebar.right"
                )
            }
            .buttonStyle(.bordered)
            .tint(controller.showSubtitlesPanel ? theme.brand : nil)
            .help(String(localized: "player.toggle_studio"))

            Menu {
                if let mediaURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([mediaURL])
                    } label: {
                        Label(String(localized: "action.reveal_in_finder"), systemImage: "folder")
                    }
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.url, forType: .string)
                } label: {
                    Label(String(localized: "action.copy_url"), systemImage: "link")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(theme.well)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }

    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
        // Ignore shortcuts when Command or Control is held so system/menu shortcuts pass through.
        if press.modifiers.contains(.command) || press.modifiers.contains(.control) {
            return .ignored
        }

        switch press.key {
        case .space:
            controller.handleSpace()
            return .handled
        case .leftArrow:
            if press.modifiers.contains(.shift) {
                controller.seek(by: -10)
            } else {
                controller.prevSentence()
            }
            return .handled
        case .rightArrow:
            if press.modifiers.contains(.shift) {
                controller.seek(by: 10)
            } else {
                controller.nextSentence()
            }
            return .handled
        case .escape:
            onBack()
            return .handled
        default:
            break
        }

        let ch = press.characters.lowercased()
        switch ch {
        case "[":
            controller.prevSentence()
            return .handled
        case "]":
            controller.nextSentence()
            return .handled
        case "r":
            controller.repeatCurrentSentence()
            return .handled
        case "b":
            controller.toggleMaskAll()
            return .handled
        case "l":
            controller.toggleLoopSentence()
            return .handled
        case "s":
            controller.toggleSubtitlesPanel()
            return .handled
        case "0":
            controller.resetRate()
            return .handled
        default:
            return .ignored
        }
    }
}
