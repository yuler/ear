import SwiftUI
import UIKit

final class EarAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        FullscreenDeviceController.supportedOrientationMask
    }
}

@main
struct EarApp: App {
    @UIApplicationDelegateAdaptor(EarAppDelegate.self) private var appDelegate
    @State private var engine = MirrorEngine()
    @State private var playerSession = PlayerSession()
    @State private var sceneCoordinator = AppSceneCoordinator()

    var body: some Scene {
        WindowGroup {
            EarSceneRootView(
                engine: engine,
                playerSession: playerSession,
                coordinator: sceneCoordinator
            )
            .preferredColorScheme(
                playerSession.prefersLightStatusBar
                    ? .dark
                    : engine.settings.appearance.colorScheme
            )
            .tint(EarTheme.brandBlue)
        }
    }
}

@MainActor
@Observable
final class AppSceneCoordinator {
    private var activeScenes: Set<UUID> = []
    private var foregroundScenes: Set<UUID> = []
    private var hasActiveAudio: Bool = false
    private var pollingTask: Task<Void, Never>?

    var hasActiveScene: Bool { !activeScenes.isEmpty }

    func startIfNeeded(engine: MirrorEngine) {
        guard pollingTask == nil else { return }
        pollingTask = Task { @MainActor [weak self] in
            await engine.hydrate()
            await engine.pollAllMacs()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self else { return }
                if self.hasActiveScene && (!engine.macs.isEmpty || engine.isInGroup) {
                    await engine.pollAllMacs()
                }
            }
        }
    }

    func updateScene(_ id: UUID, phase: ScenePhase, hasActiveAudio: Bool, engine: MirrorEngine) {
        self.hasActiveAudio = hasActiveAudio
        switch phase {
        case .active:
            activeScenes.insert(id)
            foregroundScenes.insert(id)
        case .inactive:
            activeScenes.remove(id)
            foregroundScenes.insert(id)
        case .background:
            activeScenes.remove(id)
            foregroundScenes.remove(id)
        @unknown default:
            break
        }
        engine.setAppLifecycle(isBackground: foregroundScenes.isEmpty, hasActiveAudio: self.hasActiveAudio)
    }

    func updateAudioState(isPlaying: Bool, engine: MirrorEngine) {
        hasActiveAudio = isPlaying
        engine.setAppLifecycle(isBackground: foregroundScenes.isEmpty, hasActiveAudio: hasActiveAudio)
    }

    func removeScene(_ id: UUID, engine: MirrorEngine) {
        activeScenes.remove(id)
        foregroundScenes.remove(id)
        engine.setAppLifecycle(isBackground: foregroundScenes.isEmpty, hasActiveAudio: hasActiveAudio)
    }
}

private struct EarSceneRootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var environmentColorScheme
    let engine: MirrorEngine
    let playerSession: PlayerSession
    let coordinator: AppSceneCoordinator

    @State private var sceneId = UUID()
    @State private var incomingDeepLink: IncomingDeepLink?
    @State private var lastSystemColorScheme: ColorScheme = .light

    private var resolvedAppColorScheme: ColorScheme {
        if let explicit = engine.settings.appearance.colorScheme {
            return explicit
        }
        return playerSession.prefersLightStatusBar ? lastSystemColorScheme : environmentColorScheme
    }

    var body: some View {
        LibraryView(
            engine: engine,
            playerSession: playerSession,
            incomingDeepLink: $incomingDeepLink
        )
        .environment(\.colorScheme, resolvedAppColorScheme)
        .onChange(of: environmentColorScheme, initial: true) { _, scheme in
            if !playerSession.prefersLightStatusBar {
                lastSystemColorScheme = scheme
            }
        }
        .task {
            coordinator.updateScene(sceneId, phase: scenePhase, hasActiveAudio: playerSession.isPlaying, engine: engine)
            coordinator.startIfNeeded(engine: engine)
        }
        .onChange(of: scenePhase) { _, phase in
            coordinator.updateScene(sceneId, phase: phase, hasActiveAudio: playerSession.isPlaying, engine: engine)
        }
        .onChange(of: playerSession.isPlaying) { _, isPlaying in
            coordinator.updateAudioState(isPlaying: isPlaying, engine: engine)
        }
        .onDisappear {
            coordinator.removeScene(sceneId, engine: engine)
        }
        .onOpenURL { url in
            if let link = MirrorValidation.parseDeepLink(url.absoluteString) {
                incomingDeepLink = link
            }
        }
    }
}
