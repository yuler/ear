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
        slider?.sendActions(for: .valueChanged)
        slider?.sendActions(for: .touchUpInside)
    }
}

struct HiddenSystemVolumeView: UIViewRepresentable {
    let bridge: SystemVolumeBridge

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        view.clipsToBounds = true
        if let slider = Self.findVolumeSlider(in: view) {
            bridge.slider = slider
        }
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        if bridge.slider == nil, let slider = Self.findVolumeSlider(in: uiView) {
            bridge.slider = slider
        }
    }

    private static func findVolumeSlider(in view: UIView) -> UISlider? {
        for subview in view.subviews {
            if let slider = subview as? UISlider {
                return slider
            }
            if let nested = findVolumeSlider(in: subview) {
                return nested
            }
        }
        return nil
    }
}

@MainActor
enum FullscreenDeviceController {
    static var supportedOrientationMask: UIInterfaceOrientationMask = defaultOrientationMask

    private static var defaultOrientationMask: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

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
            guard !isPortraitVideo else { return }
            supportedOrientationMask = .landscape
            notifyOrientationUpdate(in: scene)
            let target: UIInterfaceOrientationMask = scene.interfaceOrientation == .landscapeLeft
                ? .landscapeLeft
                : .landscapeRight
            let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: target)
            scene.requestGeometryUpdate(prefs) { _ in }
        } else {
            supportedOrientationMask = defaultOrientationMask
            notifyOrientationUpdate(in: scene)
            if UIDevice.current.userInterfaceIdiom == .phone && !isPortraitVideo {
                let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: .portrait)
                scene.requestGeometryUpdate(prefs) { _ in }
            }
        }
    }

    static func releaseOrientationLock() {
        guard let scene = activeWindowScene() else { return }
        guard supportedOrientationMask != defaultOrientationMask else { return }
        supportedOrientationMask = defaultOrientationMask
        notifyOrientationUpdate(in: scene)
    }

    private static func notifyOrientationUpdate(in scene: UIWindowScene) {
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            window.rootViewController?.presentedViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}
