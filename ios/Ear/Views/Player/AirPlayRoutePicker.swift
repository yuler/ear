import AVKit
import SwiftUI
import UIKit

/// Native iOS AirPlay route picker styled to match Ear's bottom control bar buttons.
struct AirPlayRoutePickerButton: UIViewRepresentable {
    let brandColor: Color
    let active: Bool
    var isInteractive: Bool = true

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = UIColor.white.withAlphaComponent(0.92)
        picker.activeTintColor = UIColor(brandColor)
        picker.isUserInteractionEnabled = isInteractive
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = active ? UIColor(brandColor) : UIColor.white.withAlphaComponent(0.92)
        uiView.activeTintColor = UIColor(brandColor)
        if uiView.isUserInteractionEnabled != isInteractive {
            uiView.isUserInteractionEnabled = isInteractive
        }
    }
}

/// Replaces the inline video stage while AirPlay is streaming to an external TV.
struct AirPlayStageCard: View {
    let thumbURL: URL?
    let remoteThumbnailURL: String?
    let deviceName: String?
    let brandColor: Color
    let copy: AppCopy

    var body: some View {
        ZStack {
            backdrop
                .overlay(Color.black.opacity(0.62))

            VStack(spacing: 10) {
                Image(systemName: "airplayvideo")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(brandColor)

                Text(copy.airplayingTo(deviceName ?? "AirPlay"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                AirPlayRoutePickerButton(brandColor: brandColor, active: true)
                    .frame(width: 40, height: 34)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .background(.ultraThinMaterial.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(.white.opacity(0.16), lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private var backdrop: some View {
        if let thumbURL, let uiImage = UIImage(contentsOfFile: thumbURL.path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .blur(radius: 18)
                .scaleEffect(1.12)
                .clipped()
        } else if let raw = remoteThumbnailURL, let remote = URL(string: raw), !raw.isEmpty {
            AsyncImage(url: remote) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 18)
                        .scaleEffect(1.12)
                        .clipped()
                } else {
                    Color.black
                }
            }
        } else {
            Color.black
        }
    }
}
