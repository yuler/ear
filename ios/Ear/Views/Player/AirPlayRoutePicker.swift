import AVKit
import SwiftUI
import UIKit

/// Native iOS AirPlay route picker with delegate callback so Ear can re-enable
/// `allowsExternalPlayback` right before the system route sheet opens.
struct AirPlayRoutePickerButton: UIViewRepresentable {
    let brandColor: Color
    let active: Bool
    var isInteractive: Bool = true
    var onWillBeginPresentingRoutes: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(onWillBeginPresentingRoutes: onWillBeginPresentingRoutes)
    }

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = active ? UIColor(brandColor) : UIColor.label
        picker.activeTintColor = UIColor(brandColor)
        picker.isUserInteractionEnabled = isInteractive
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        context.coordinator.onWillBeginPresentingRoutes = onWillBeginPresentingRoutes
        uiView.tintColor = active ? UIColor(brandColor) : UIColor.label
        uiView.activeTintColor = UIColor(brandColor)
        if uiView.isUserInteractionEnabled != isInteractive {
            uiView.isUserInteractionEnabled = isInteractive
        }
    }

    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        var onWillBeginPresentingRoutes: (() -> Void)?

        init(onWillBeginPresentingRoutes: (() -> Void)?) {
            self.onWillBeginPresentingRoutes = onWillBeginPresentingRoutes
        }

        func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
            onWillBeginPresentingRoutes?()
        }
    }
}

/// Blurred thumbnail backdrop shown behind remote-control chrome while casting via AirPlay or DLNA.
/// Uses `Color.black.overlay(...)` so `scaledToFill()` never expands the parent `ZStack` width.
struct AirPlayStageCard: View {
    let thumbURL: URL?
    let remoteThumbnailURL: String?

    var body: some View {
        Color.black
            .overlay {
                backdrop
                    .blur(radius: 20)
                    .scaleEffect(1.12)
            }
            .overlay(Color.black.opacity(0.62))
            .clipped()
    }

    @ViewBuilder
    private var backdrop: some View {
        if let thumbURL, let uiImage = UIImage(contentsOfFile: thumbURL.path) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
        } else if let raw = remoteThumbnailURL, let remote = URL(string: raw), !raw.isEmpty {
            AsyncImage(url: remote) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.black
                }
            }
        } else {
            Color.black
        }
    }
}

/// Compact floating status pill positioned above center transport controls while casting,
/// giving the user a clear device indicator and a 1-tap exit button without overlapping controls.
struct CastingStatusBanner: View {
    let deviceName: String?
    let isDLNA: Bool
    let brandColor: Color
    let copy: AppCopy
    let onSwitchDevice: () -> Void
    let onStopCasting: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSwitchDevice) {
                HStack(spacing: 6) {
                    Image(systemName: isDLNA ? "tv" : "airplayvideo")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(brandColor)

                    Text(copy.castingTo(deviceName ?? "TV"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(.white.opacity(0.22))
                .frame(width: 1, height: 14)

            Button(action: onStopCasting) {
                Text(copy.stopCasting)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.18), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.stopCasting)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.black.opacity(0.42), in: Capsule())
        .overlay(
            Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75)
        )
        .environment(\.colorScheme, .dark)
    }
}
