import SwiftUI

struct PlayerBottomDockView: View {
    let isPlaying: Bool
    let hasMedia: Bool
    let hasSentences: Bool
    let maskAll: Bool
    let sentencePause: Bool
    let rate: PlaybackRate
    let isRegularWidth: Bool
    var isCompactHeight: Bool = false
    let theme: EarTheme
    let copy: AppCopy

    let onToggleMask: () -> Void
    let onPrevSentence: () -> Void
    let onTogglePlay: () -> Void
    let onRepeatCurrent: () -> Void
    let onNextSentence: () -> Void
    let onToggleSentencePause: () -> Void
    let onCycleRate: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            dockToggleButton(
                icon: maskAll ? "eye.slash.fill" : "eye.fill",
                active: maskAll,
                label: copy.blindMask,
                action: onToggleMask
            )

            Spacer(minLength: 0)

            dockIconButton(
                icon: "backward.end.fill",
                disabled: !hasSentences,
                action: onPrevSentence
            )

            Spacer(minLength: 0)

            Button(action: onTogglePlay) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font((isCompactHeight ? Font.subheadline : Font.body).weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: isCompactHeight ? 44 : 52, height: isCompactHeight ? 32 : 36)
                    .background(theme.brand, in: Capsule())
            }
            .disabled(!hasMedia)
            .opacity(hasMedia ? 1.0 : 0.45)
            .accessibilityLabel(isPlaying ? copy.pause : copy.play)

            Spacer(minLength: 0)

            dockIconButton(
                icon: "arrow.counterclockwise",
                disabled: !hasMedia,
                action: onRepeatCurrent
            )

            Spacer(minLength: 0)

            dockIconButton(
                icon: "forward.end.fill",
                disabled: !hasSentences,
                action: onNextSentence
            )

            Spacer(minLength: 0)

            dockToggleButton(
                icon: sentencePause ? "text.line.last.and.arrowtriangle.forward" : "text.justify.left",
                active: sentencePause,
                label: copy.sentencePause,
                action: onToggleSentencePause
            )

            Spacer(minLength: 0)

            Button(action: onCycleRate) {
                Text(rate.label)
                    .font(.system(size: isCompactHeight ? 11 : 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(rate != .x1_0 ? theme.brand : .primary)
                    .frame(minWidth: isCompactHeight ? 34 : 38, minHeight: isCompactHeight ? 28 : 32)
                    .padding(.horizontal, isCompactHeight ? 5 : 6)
                    .background(
                        rate != .x1_0 ? theme.brandSoft : theme.well,
                        in: Capsule()
                    )
            }
        }
        .padding(.horizontal, isCompactHeight ? 10 : 14)
        .padding(.vertical, isCompactHeight ? 6 : 8)
        .frame(maxWidth: isRegularWidth ? 560 : .infinity)
        .frame(maxWidth: .infinity)
        .background(theme.card)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.line).frame(height: 0.5)
        }
    }

    private func dockToggleButton(icon: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: isCompactHeight ? 15 : 16, weight: .medium))
                .foregroundStyle(active ? theme.brand : .secondary)
                .frame(width: isCompactHeight ? 32 : 36, height: isCompactHeight ? 30 : 34)
                .background(active ? theme.brandSoft : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .accessibilityLabel(label)
    }

    private func dockIconButton(icon: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: isCompactHeight ? 16 : 17, weight: .medium))
                .foregroundStyle(disabled ? .tertiary : .primary)
                .frame(width: isCompactHeight ? 30 : 34, height: isCompactHeight ? 30 : 34)
        }
        .disabled(disabled)
    }
}
