import SwiftUI
import UIKit

/// Attached tab toolbar for caption edit mode, matching `SubtitleBlockerToolbar`.
struct VideoCaptionToolbar: View {
    let fontScale: Double
    let width: CGFloat
    let height: CGFloat
    let isNearTop: Bool
    let isFlush: Bool
    let brandColor: Color
    let copy: AppCopy
    let onDecreaseFont: () -> Void
    let onIncreaseFont: () -> Void
    let onReset: () -> Void
    let onClose: () -> Void

    private var canDecrease: Bool { fontScale > CaptionFontScale.minScale + 0.001 }
    private var canIncrease: Bool { fontScale < CaptionFontScale.maxScale - 0.001 }

    var body: some View {
        let topR: CGFloat = (isFlush && isNearTop) ? 0 : 10
        let bottomR: CGFloat = (isFlush && !isNearTop) ? 0 : 10
        let tabShape = UnevenRoundedRectangle(
            topLeadingRadius: topR,
            bottomLeadingRadius: bottomR,
            bottomTrailingRadius: bottomR,
            topTrailingRadius: topR,
            style: .continuous
        )

        HStack(spacing: 5) {
            Button {
                onDecreaseFont()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarText("A-", enabled: canDecrease)
            }
            .buttonStyle(.plain)
            .disabled(!canDecrease)
            .accessibilityLabel(copy.decreaseCaptionSize)

            Text("\(Int((fontScale * 100).rounded()))%")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
                .frame(minWidth: 32, alignment: .center)

            Button {
                onIncreaseFont()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarText("A+", enabled: canIncrease)
            }
            .buttonStyle(.plain)
            .disabled(!canIncrease)
            .accessibilityLabel(copy.increaseCaptionSize)

            Spacer(minLength: 2)

            Button {
                onReset()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarIcon("arrow.counterclockwise")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.resetCaption)

            Button {
                onClose()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarIcon("xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.hideSubtitles)
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: height)
        .background(Color.black.opacity(0.86), in: tabShape)
        .overlay(tabShape.stroke(brandColor.opacity(0.88), lineWidth: 1.25))
    }

    private func toolbarText(_ title: String, enabled: Bool) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white.opacity(enabled ? 0.9 : 0.35))
            .frame(width: 24, height: 22)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(.white.opacity(0.16), lineWidth: 0.75)
            )
    }

    private func toolbarIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.8))
            .frame(width: 22, height: 22)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(.white.opacity(0.16), lineWidth: 0.75)
            )
    }
}
