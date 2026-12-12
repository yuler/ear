import AVFoundation
import Foundation

extension PlayerSession {
    func configureAirPlayPlayback() {
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        installExternalPlaybackObservers()
    }

    private func installExternalPlaybackObservers() {
        externalPlaybackObservation = player.observe(\.isExternalPlaybackActive, options: [.initial, .new]) { [weak self] avPlayer, _ in
            let active = avPlayer.isExternalPlaybackActive
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isExternalPlaybackActive = active
                self.refreshExternalPlaybackRouteName()
            }
        }
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshExternalPlaybackRouteName()
            }
        }
    }

    func refreshExternalPlaybackRouteName() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        if let airplay = outputs.first(where: { $0.portType == .airPlay }) {
            externalPlaybackDeviceName = airplay.portName
        } else if isExternalPlaybackActive {
            externalPlaybackDeviceName = outputs.first?.portName
        } else {
            externalPlaybackDeviceName = nil
        }
    }
}
