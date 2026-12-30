import SwiftUI

struct LibraryBottomOverlayView: View {
    let toast: LibraryToastMessage?
    let showBottomMiniPlayer: Bool
    let isRegularWidth: Bool
    let playerPresentation: PlayerPresentationCoordinator
    let playerSession: PlayerSession
    let theme: EarTheme
    let copy: AppCopy
    let onDismissToast: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if let toast {
                LibraryToastBanner(
                    message: toast,
                    undoLabel: copy.undo,
                    onUndo: {
                        onDismissToast()
                        toast.undo?()
                    }
                )
                .frame(maxWidth: isRegularWidth ? 440 : .infinity)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if showBottomMiniPlayer {
                MiniPlayerPresentationHost(
                    presentation: playerPresentation,
                    session: playerSession,
                    theme: theme,
                    copy: copy,
                    isRegularWidth: isRegularWidth,
                    onExpand: {
                        if let activeId = playerSession.videoId {
                            playerPresentation.present(videoId: activeId, fromMiniPlayer: true, session: playerSession)
                        }
                    },
                    onClose: {
                        withAnimation(.snappy(duration: 0.24)) {
                            playerSession.close()
                        }
                    }
                )
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

struct LibraryModalsModifier: ViewModifier {
    @Bindable var engine: MirrorEngine
    let playerSession: PlayerSession
    @Binding var settingsPresented: Bool
    @Binding var remoteControlPresented: Bool
    let remoteControlInitialDeviceId: String?
    @Binding var pairSheetMode: PairSheetMode?
    @Binding var removedSheetPresented: Bool
    @Binding var batchDeleteConfirmPresented: Bool
    @Binding var groupDeleteTarget: MirrorItemView?
    let removedItems: [MirrorItemView]
    let selectedCount: Int
    let theme: EarTheme
    let copy: AppCopy
    let onConnected: (PairConnectionResult) -> Void
    let onCommitBatchDelete: () -> Void
    let onCommitGroupDelete: (MirrorItemView) -> Void
    let onToast: (String) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $settingsPresented) {
                SettingsSheetView(
                    engine: engine,
                    onPairNew: {
                        settingsPresented = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            pairSheetMode = .scanner
                        }
                    },
                    onToast: onToast
                )
            }
            .sheet(isPresented: $remoteControlPresented) {
                RemoteControlSheetView(
                    engine: engine,
                    playerSession: playerSession,
                    initialDeviceId: remoteControlInitialDeviceId,
                    theme: theme,
                    copy: copy,
                    onToast: onToast
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $pairSheetMode) { mode in
                PairSheetView(
                    engine: engine,
                    initialMode: mode,
                    onConnected: onConnected
                )
            }
            .sheet(isPresented: $removedSheetPresented) {
                RemovedVideosSheetView(
                    items: removedItems,
                    copy: copy,
                    onRemirror: { videoId in
                        engine.remirror(videoId: videoId)
                        if removedItems.count <= 1 {
                            removedSheetPresented = false
                        }
                    }
                )
            }
            .alert(copy.batchDeleteAlertTitle, isPresented: $batchDeleteConfirmPresented) {
                Button(copy.cancel, role: .cancel) {}
                Button(copy.delete, role: .destructive, action: onCommitBatchDelete)
            } message: {
                Text(copy.batchDeleteAlertMessage(selectedCount))
            }
            .alert(
                copy.deleteFromGroupAlertTitle,
                isPresented: Binding(
                    get: { groupDeleteTarget != nil },
                    set: { if !$0 { groupDeleteTarget = nil } }
                ),
                presenting: groupDeleteTarget
            ) { target in
                Button(copy.cancel, role: .cancel) {}
                Button(copy.deleteFromGroup, role: .destructive) {
                    onCommitGroupDelete(target)
                }
            } message: { target in
                Text(copy.deleteFromGroupAlertMessage(target.title))
            }
    }
}
