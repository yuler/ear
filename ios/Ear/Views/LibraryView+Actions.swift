import SwiftUI
import UIKit

extension LibraryView {
    func handleIncomingRemoteCommand(_ command: RemoteControlCommand) {
        if command.action == .openVideo {
            guard let videoId = command.videoId, !videoId.isEmpty else { return }
            let existingTitle = engine.library.first(where: { $0.videoId == videoId })?.title ?? ""
            let existingDuration = engine.localItems[videoId]?.durationMs.map { Double($0) / 1000.0 }
            let session = NowPlayingPresence(
                deviceId: command.fromDeviceId,
                deviceName: command.fromDeviceName,
                role: .hub,
                videoId: videoId,
                title: existingTitle,
                positionSec: max(0, command.positionSec ?? 0),
                durationSec: existingDuration,
                isPlaying: true,
                updatedAt: command.sentAt
            )
            handleHandoff(session)
            return
        }
        playerSession.applyRemoteCommand(command)
    }

    func handleHandoff(_ session: NowPlayingPresence) {
        if isSearchPresented {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
        }
        playerSession.stageHandoff(session)
        playerPresentation.present(
            videoId: session.videoId,
            fromMiniPlayer: false,
            sourceFrame: nil,
            session: playerSession
        )
    }

    func handleTap(_ item: MirrorItemView, sourceFrame: CGRect? = nil) {
        if item.status == .ready {
            if isSearchPresented {
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder),
                    to: nil,
                    from: nil,
                    for: nil
                )
            }
            let fromMini = playerSession.videoId == item.videoId && playerSession.showMiniPlayer && !isSearchPresented
            playerPresentation.present(
                videoId: item.videoId,
                fromMiniPlayer: fromMini,
                sourceFrame: fromMini ? nil : sourceFrame,
                preferSourceCardOnDismiss: isSearchPresented,
                session: playerSession
            )
            return
        }
        engine.prioritize(videoId: item.videoId)
        switch item.status {
        case .syncing:
            showToast(copy.toastSyncingTap(Int((item.progress * 100).rounded())))
        case .away:
            showToast(copy.toastAwayTap(item.sources.first?.shortName ?? item.fallbackSourceShortName ?? ""))
        default:
            showToast(copy.toastPrioritized(item.title))
        }
    }

    func handleDelete(_ item: MirrorItemView) {
        if playerSession.videoId == item.videoId {
            playerSession.close()
        }
        pendingDeleteTasks[item.videoId]?.cancel()
        let previous = engine.deleteLocal(videoId: item.videoId)
        let videoId = item.videoId
        pendingDeleteTasks[videoId] = Task {
            try? await Task.sleep(for: .seconds(4.2))
            guard !Task.isCancelled else { return }
            pendingDeleteTasks.removeValue(forKey: videoId)
            await engine.commitDeleteFiles(videoId: videoId)
        }
        showToast(copy.toastDeleted(item.title), undo: {
            pendingDeleteTasks[videoId]?.cancel()
            pendingDeleteTasks.removeValue(forKey: videoId)
            engine.restoreLocal(videoId: videoId, previous: previous)
        })
    }

    func commitBatchDelete() {
        let targets = libraryItems.filter { selectedIds.contains($0.videoId) }
        guard !targets.isEmpty else { return }

        var previousById: [String: LocalItemRecord?] = [:]
        for item in targets {
            if playerSession.videoId == item.videoId {
                playerSession.close()
            }
            pendingDeleteTasks[item.videoId]?.cancel()
            previousById[item.videoId] = engine.deleteLocal(videoId: item.videoId)
            let videoId = item.videoId
            pendingDeleteTasks[videoId] = Task {
                try? await Task.sleep(for: .seconds(4.2))
                guard !Task.isCancelled else { return }
                pendingDeleteTasks.removeValue(forKey: videoId)
                await engine.commitDeleteFiles(videoId: videoId)
            }
        }

        let count = targets.count
        let ids = targets.map(\.videoId)
        exitSelectionMode()
        showToast(copy.toastDeletedBatch(count), undo: {
            for videoId in ids {
                pendingDeleteTasks[videoId]?.cancel()
                pendingDeleteTasks.removeValue(forKey: videoId)
                if let previous = previousById[videoId] {
                    engine.restoreLocal(videoId: videoId, previous: previous)
                }
            }
        })
    }

    func commitGroupDelete(_ item: MirrorItemView) {
        if playerSession.videoId == item.videoId {
            playerSession.close()
        }
        pendingDeleteTasks[item.videoId]?.cancel()
        pendingDeleteTasks.removeValue(forKey: item.videoId)
        Task {
            await engine.deleteVideoFromGroup(videoId: item.videoId)
            showToast(copy.toastDeletedFromGroup(item.title))
        }
    }

    func showToast(_ text: String, undo: (() -> Void)? = nil) {
        toastTask?.cancel()
        let message = LibraryToastMessage(text: text, undo: undo)
        toast = message
        toastTask = Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2.6 : 4.0))
            guard !Task.isCancelled else { return }
            if toast?.id == message.id { toast = nil }
        }
    }
}
