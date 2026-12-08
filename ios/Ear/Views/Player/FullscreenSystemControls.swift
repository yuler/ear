import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

@MainActor
final class SystemVolumeBridge {
    weak var slider: UISlider?

    func currentVolume() -> Float {
        if let slider {
            return slider.value
        }
        return AVAudioSession.sharedInstance().outputVolume
    }

    func setVolume(_ value: Float) {
        let clamped = min(1, max(0, value))
        slider?.setValue(clamped, animated: false)
        slider?.sendActions(for: .touchUpInside)
    }
}

struct HiddenSystemVolumeView: UIViewRepresentable {
    let bridge: SystemVolumeBridge

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.clipsToBounds = true
        if let slider = view.subviews.compactMap({ $0 as? UISlider }).first {
            bridge.slider = slider
        }
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        if bridge.slider == nil, let slider = uiView.subviews.compactMap({ $0 as? UISlider }).first {
            bridge.slider = slider
        }
    }
}

@MainActor
enum FullscreenDeviceController {
    static func activeWindowScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    static func currentScreenBrightness() -> Float {
        Float(activeWindowScene()?.screen.brightness ?? 0.5)
    }

    static func setScreenBrightness(_ value: Float) {
        activeWindowScene()?.screen.brightness = CGFloat(min(1, max(0, value)))
    }

    static func requestOrientation(enteringFullscreen: Bool, isPortraitVideo: Bool) {
        guard let scene = activeWindowScene() else { return }
        if enteringFullscreen {
            if !isPortraitVideo {
                let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: .landscapeRight)
                scene.requestGeometryUpdate(prefs) { _ in }
            }
        } else if UIDevice.current.userInterfaceIdiom == .phone && !isPortraitVideo {
            let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: .portrait)
            scene.requestGeometryUpdate(prefs) { _ in }
        }
    }
}
