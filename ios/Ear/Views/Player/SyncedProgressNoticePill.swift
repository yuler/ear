import SwiftUI
import UIKit

/// Subtle auto-dismissing top pill shown in the player when resuming synced study progress
/// or streaming via Stream-then-Mirror handoff from another device.
struct SyncedProgressNoticePill: View {
    let notice: SyncedProgressNotice
    let brandColor: Color
    let copy: AppCopy
    let onTapDismiss: () -> Void

    private var label: String {
        if notice.isStreaming {
            return copy.handoffStreamingNotice(deviceName: notice.deviceName)
        }
        let timeText = StudyStateMerge.formatPlaybackPosition(notice.positionSec)
        return copy.syncedFromNotice(deviceName: notice.deviceName, timeText: timeText)
    }

    var body: some View {
        Button(action: onTapDismiss) {
            HStack(spacing: 6) {
                Image(systemName: notice.isStreaming ? "dot.radiowaves.left.and.right" : "arrow.triangle.2.circlepath")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(brandColor)
                Text(label)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.black.opacity(0.76), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
    }
}

struct SyncedProgressNoticeOverlay: View {
    let notice: SyncedProgressNotice
    let fullWidth: CGFloat
    let topSafeArea: CGFloat
    let cardOrigin: CGPoint
    let brandColor: Color
    let copy: AppCopy
    let onTapDismiss: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            SyncedProgressNoticePill(
                notice: notice,
                brandColor: brandColor,
                copy: copy,
                onTapDismiss: onTapDismiss
            )
            Spacer(minLength: 0)
        }
        .frame(width: fullWidth)
        .padding(.top, max(12, topSafeArea) + 10)
        .offset(x: -cardOrigin.x, y: -cardOrigin.y)
        .transition(.opacity.combined(with: .move(edge: .top)))
        .zIndex(20)
    }
}

extension VideoDetailView {
    func toggleFullscreenByButton() {
        if isFullscreen {
            exitFullscreen(requestPortrait: true)
        } else {
            enterFullscreen(triggeredByRotation: false)
        }
    }

    func enterFullscreen(triggeredByRotation: Bool) {
        guard !isFullscreen else { return }
        fullscreenLockedByButton = !triggeredByRotation
        withAnimation(.easeInOut(duration: 0.24)) {
            isFullscreen = true
        }
        if !triggeredByRotation {
            FullscreenDeviceController.requestOrientation(enteringFullscreen: true, isPortraitVideo: isPortraitVideo)
        }
    }

    func exitFullscreen(requestPortrait: Bool) {
        guard isFullscreen else { return }
        fullscreenLockedByButton = false
        withAnimation(.easeInOut(duration: 0.24)) {
            isFullscreen = false
        }
        if requestPortrait {
            FullscreenDeviceController.requestOrientation(enteringFullscreen: false, isPortraitVideo: isPortraitVideo)
        } else {
            FullscreenDeviceController.releaseOrientationLock()
        }
    }

    func handlePhysicalOrientationChange() {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              !isPortraitVideo,
              !isAudioOnly,
              session.mediaURL != nil,
              !infoPresented,
              !rawSubsPresented,
              noteSheetSentence == nil else {
            return
        }

        let orientation = UIDevice.current.orientation
        if orientation.isLandscape {
            if isFullscreen {
                if fullscreenLockedByButton {
                    fullscreenLockedByButton = false
                    FullscreenDeviceController.releaseOrientationLock()
                }
            } else {
                enterFullscreen(triggeredByRotation: true)
            }
        } else if orientation == .portrait {
            if isFullscreen && !fullscreenLockedByButton {
                exitFullscreen(requestPortrait: false)
            }
        }
    }

    func toggleLayoutMode(current: PlayerLayoutMode, autoMode: PlayerLayoutMode) {
        let next: PlayerLayoutMode = current == .side ? .stacked : .side
        withAnimation(.easeInOut(duration: 0.24)) {
            layoutOverride = (next == autoMode) ? nil : next
        }
    }

    func toggleSubtitles() {
        let nextShow = !showSubtitles
        withAnimation(.easeInOut(duration: 0.22)) {
            engine.updateShowSubtitles(nextShow)
        }
        session.refreshPlaybackTime(showSubtitles: nextShow)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func toggleVideoCaptions() {
        withAnimation(.easeInOut(duration: 0.18)) {
            engine.updateShowVideoCaptions(!showVideoCaptions)
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func toggleBilingual() {
        guard session.hasSecondaryCaptions else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            engine.updateShowBilingualSubtitles(!showBilingual)
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func copySentence(_ sentence: Sentence) {
        UIPasteboard.general.string = sentence.text
        onToast(copy.toastCopied)
    }
}
