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
        PlayerGestureLog.logger.debug(
            "stage tap: controlsVisible=\(self.controlsVisible) showOverlay=\(self.showOverlay) menuOpen=\(self.isMoreMenuOpen) boosted=\(self.isBoosted2x) blockerFocused=\(self.blockerFocused) captionFocused=\(self.captionFocused) morph=\(Double(self.morphProgress)) chromeOpacity=\(self.chromeOpacity) playing=\(self.isPlaying) fullscreen=\(self.isFullscreen)"
        )
        if isMoreMenuOpen {
            // The tap that dismisses the menu may leak through, so swallow it. But a missed
            // `willEndFor` must not leave the flag stuck and block every later tap and auto-hide.
            isMoreMenuOpen = false
            return
        }
        // Self-heal if a cancelled long-press left 2x boost hiding the overlay.
        if isBoosted2x {
            onSetSpeedBoost(false)
        }
        if isExternalPlaybackActive {
            hideTask?.cancel()
            controlsVisible = true
            return
        }
        let wasVisible = controlsVisible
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
        if isPlaying && !isScrubbing && !isMoreMenuOpen && !isExternalPlaybackActive {
            scheduleAutoHide()
        } else {
            hideTask?.cancel()
        }
    }

    func scheduleAutoHide() {
        hideTask?.cancel()
        guard !isScrubbing && !isMoreMenuOpen && !isExternalPlaybackActive else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(isFullscreen ? 3.0 : 2.6))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if isPlaying && !isScrubbing && !isMoreMenuOpen && !isExternalPlaybackActive {
                    controlsVisible = false
                }
            }
        }
    }

    /// Clears transient overlay/gesture locks and flushes UIKit recognizers so an interrupted
    /// rotation, focus-layer unmount, or background switch can never leave fullscreen stuck.
    func resetTransientInteractionState(revealControls: Bool = false, reason: String) {
        PlayerGestureLog.logger.debug(
            "reset stage state (\(reason, privacy: .public)): fullscreen=\(self.isFullscreen) reveal=\(revealControls) controlsVisible=\(self.controlsVisible) blockerFocused=\(self.blockerFocused) captionFocused=\(self.captionFocused) menuOpen=\(self.isMoreMenuOpen) scrubbing=\(self.isScrubbing) boosted=\(self.isBoosted2x)"
        )
        hudHideTask?.cancel()
        hudFeedback = nil
        blockerFocused = false
        captionFocused = false
        isScrubbing = false
        isMoreMenuOpen = false
        gestureResetToken &+= 1
        if isBoosted2x {
            onSetSpeedBoost(false)
        }
        if revealControls {
            controlsVisible = true
            if isPlaying {
                scheduleAutoHide()
            } else {
                hideTask?.cancel()
            }
        }
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .inactive, .background:
            resetTransientInteractionState(revealControls: false, reason: "scene-\(String(describing: phase))")
        case .active:
            if isFullscreen {
                // Zero-clutter system escape: returning to foreground in fullscreen always
                // flushes stuck gesture/focus states and reveals controls.
                resetTransientInteractionState(revealControls: true, reason: "scene-active-fullscreen")
            } else {
                gestureResetToken &+= 1
            }
        @unknown default:
            break
        }
    }
}
