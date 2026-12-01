import SwiftUI
import UIKit

struct SubtitleBlockerToolbar: View {
    @Binding var intensity: Double
    let width: CGFloat
    let height: CGFloat
    let isNearTop: Bool
    let brandColor: Color
    let copy: AppCopy
    let onCommitIntensity: (Double) -> Void
    let onReset: () -> Void
    let onClose: () -> Void

    var body: some View {
        let tabShape = UnevenRoundedRectangle(
            topLeadingRadius: isNearTop ? 0 : 10,
            bottomLeadingRadius: isNearTop ? 10 : 0,
            bottomTrailingRadius: isNearTop ? 10 : 0,
            topTrailingRadius: isNearTop ? 0 : 10,
            style: .continuous
        )

        HStack(spacing: 6) {
            Text(copy.maskLabel)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)

            MaskIntensitySlider(
                value: $intensity,
                brandColor: brandColor,
                onCommit: onCommitIntensity
            )
            .frame(maxWidth: .infinity)

            Text("\(Int(SubtitleBlockerIntensity.clamp(intensity)))%")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 28, alignment: .trailing)

            Button {
                onReset()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarIcon("arrow.counterclockwise")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.resetBlocker)

            Button {
                onClose()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                toolbarIcon("xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.closeBlocker)
        }
        .padding(.horizontal, 8)
        .frame(width: width, height: height)
        .background(Color.black.opacity(0.86), in: tabShape)
        .overlay(tabShape.stroke(brandColor.opacity(0.88), lineWidth: 1.25))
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

private struct MaskIntensitySlider: View {
    @Binding var value: Double
    let brandColor: Color
    let onCommit: (Double) -> Void

    @State private var isDragging = false

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let progress = SubtitleBlockerIntensity.normalizedProgress(for: value)
            let thumbDiameter: CGFloat = isDragging ? 13 : 11
            let thumbX = min(max(thumbDiameter / 2.0, w * CGFloat(progress)), w - thumbDiameter / 2.0)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.22))
                    .frame(height: 4)

                Capsule()
                    .fill(brandColor)
                    .frame(width: max(4, w * CGFloat(progress)), height: 4)

                Circle()
                    .fill(brandColor)
                    .overlay(Circle().stroke(.black.opacity(0.45), lineWidth: 1))
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .position(x: thumbX, y: geo.size.height / 2.0)
            }
            .frame(height: 22)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        value = steppedIntensity(for: drag.location.x, width: w)
                    }
                    .onEnded { drag in
                        let finalVal = steppedIntensity(for: drag.location.x, width: w)
                        value = finalVal
                        isDragging = false
                        onCommit(finalVal)
                    }
            )
        }
        .frame(height: 22)
    }

    private func steppedIntensity(for x: CGFloat, width: CGFloat) -> Double {
        let ratio = min(1, max(0, Double(x / width)))
        let raw = SubtitleBlockerIntensity.minValue
            + ratio * (SubtitleBlockerIntensity.maxValue - SubtitleBlockerIntensity.minValue)
        let stepped = (raw / 5.0).rounded() * 5.0
        return SubtitleBlockerIntensity.clamp(stepped)
    }
}
