// Gesture, auto-hide, and brightness/volume handlers for `VideoStageView` (layout lives in VideoStageView.swift).
import SwiftUI
import UIKit

extension VideoStageView {
    func handleFullscreenVerticalPanBegan(_ side: FullscreenVerticalControlSide) {
        switch side {
        case .brightness:
            verticalControlStartLevel = FullscreenDeviceController.currentScreenBrightness()
        case .volume:
            verticalControlStartLevel = volumeBridge.currentVolume()
        }
    }

    func handleFullscreenVerticalPanChanged(_ side: FullscreenVerticalControlSide, translationY: CGFloat) {
        let nextLevel = PlayerGestureMath.adjustedLevel(
            startLevel: verticalControlStartLevel,
            translationY: translationY
        )
        switch side {
        case .brightness:
            FullscreenDeviceController.setScreenBrightness(nextLevel)
        case .volume:
            volumeBridge.setVolume(nextLevel)
        }
        hudFeedback = FullscreenHUDFeedback(side: side, level: nextLevel)
        hudHideTask?.cancel()
    }

    func handleFullscreenVerticalPanEnded() {
        hudHideTask?.cancel()
        hudHideTask = Task {
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                hudFeedback = nil
            }
        }
    }

    /// Sets the controls state explicitly instead of toggling, so a duplicate or late tap
    /// can never flip the overlay back to the state the user just left.
    func handleStageTap() {
        guard !isMoreMenuOpen else { return }
        let wasVisible = controlsVisible
        PlayerGestureLog.logger.debug(
            "stage tap: controlsVisible=\(wasVisible) showOverlay=\(self.showOverlay) playing=\(self.isPlaying) fullscreen=\(self.isFullscreen)"
        )
        if wasVisible {
            hideTask?.cancel()
            controlsVisible = false
        } else {
            controlsVisible = true
            if isPlaying {
                scheduleAutoHide()
            } else {
                hideTask?.cancel()
            }
        }
    }

    func handleDoubleTap(_ zone: DoubleTapSeekZone, location: CGPoint) {
        switch zone {
        case .backward:
            triggerSeekBurst(isForward: false, tapLocation: location)
        case .forward:
            triggerSeekBurst(isForward: true, tapLocation: location)
        case .center:
            onTogglePlay()
            bumpAutoHide()
        }
    }

    func triggerSeekBurst(isForward: Bool, tapLocation: CGPoint) {
        let delta = isForward ? PlayerGestureMath.seekDeltaSeconds : -PlayerGestureMath.seekDeltaSeconds
        onSeekBy(delta)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        let step = Int(PlayerGestureMath.seekDeltaSeconds)
        if let existing = seekBurst, existing.isForward == isForward {
            seekBurst = SeekBurstFeedback(
                isForward: isForward,
                totalSeconds: existing.totalSeconds + step,
                pulseId: existing.pulseId + 1,
                tapLocation: tapLocation
            )
        } else {
            seekBurst = SeekBurstFeedback(
                isForward: isForward,
                totalSeconds: step,
                pulseId: 1,
                tapLocation: tapLocation
            )
        }

        seekBurstTask?.cancel()
        seekBurstTask = Task {
            try? await Task.sleep(for: .milliseconds(780))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                seekBurst = nil
            }
        }
    }

    func handleLongPressChanged(_ active: Bool) {
        if active {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        onSetSpeedBoost(active)
    }

    func bumpAutoHide() {
        controlsVisible = true
        if isPlaying && !isScrubbing && !isMoreMenuOpen {
            scheduleAutoHide()
        } else {
            hideTask?.cancel()
        }
    }

    func scheduleAutoHide() {
        hideTask?.cancel()
        guard !isScrubbing && !isMoreMenuOpen else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(isFullscreen ? 3.0 : 2.6))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if isPlaying && !isScrubbing && !isMoreMenuOpen {
                    controlsVisible = false
                }
            }
        }
    }
}
