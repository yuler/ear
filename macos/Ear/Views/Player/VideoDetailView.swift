import AppKit
import SwiftUI

/// Immersive full-window intensive listening player (`09-desktop` 03a/03b/03c).
/// Hides the global TopBar and switches seamlessly between Stacked and Side layouts.
struct VideoDetailView: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: LibraryEntry
    let posterURL: URL?
    let mediaURL: URL?
    let paths: DataPaths
    let settings: AppSettings
    let onBack: () -> Void

    @State private var controller = PlayerController()
    @State private var layoutMode: PlayerLayoutMode = .stacked
    @State private var blockerRect: SubtitleBlockerRect = .defaultRect
    @FocusState private var isPlayerFocused: Bool

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        Group {
            if !controller.showSubtitlesPanel {
                videoStage
            } else if layoutMode == .stacked {
                VSplitView {
                    videoStage
                        .frame(minHeight: 260, idealHeight: 380, maxHeight: .infinity)
                    SubtitleStudioView(controller: controller, layoutMode: .stacked)
                        .frame(minHeight: 200, idealHeight: 300, maxHeight: .infinity)
                }
            } else {
                HSplitView {
                    videoStage
                        .frame(minWidth: 420, idealWidth: 620, maxWidth: .infinity, maxHeight: .infinity)
                    SubtitleStudioView(controller: controller, layoutMode: .side)
                        .frame(minWidth: 300, idealWidth: 380, maxWidth: 560, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var videoStage: some View {
        VideoStageView(
            entry: entry,
            mediaURL: mediaURL,
            controller: controller,
            layoutMode: $layoutMode,
            blockerRect: $blockerRect,
            onBack: onBack,
            onCommitBlockerRect: { rect in
                settings.setBlockerRect(rect, for: entry.videoId)
            },
            onResetBlockerRect: {
                settings.resetBlockerRect(for: entry.videoId)
                blockerRect = settings.blockerRect(for: entry.videoId)
            }
        )
    }

    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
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
        case "m":
            controller.toggleMute()
            return .handled
        case "0":
            controller.resetRate()
            return .handled
        default:
            return .ignored
        }
    }
}
