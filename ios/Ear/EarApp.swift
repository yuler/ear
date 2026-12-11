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
                if self.hasActiveScene && !engine.macs.isEmpty {
                    await engine.pollAllMacs()
                }
            }
        }
    }

    func updateScene(_ id: UUID, phase: ScenePhase, engine: MirrorEngine) {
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
        engine.setAppLifecycle(isBackground: foregroundScenes.isEmpty)
    }

    func removeScene(_ id: UUID, engine: MirrorEngine) {
        activeScenes.remove(id)
        foregroundScenes.remove(id)
        engine.setAppLifecycle(isBackground: foregroundScenes.isEmpty)
    }
}

private struct EarSceneRootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var environmentColorScheme
    let engine: MirrorEngine
    let playerSession: PlayerSession
    let coordinator: AppSceneCoordinator

    @State private var sceneId = UUID()
    @State private var incomingPairPayload: PairPayload?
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
            incomingPairPayload: $incomingPairPayload
        )
        .environment(\.colorScheme, resolvedAppColorScheme)
        .onChange(of: environmentColorScheme, initial: true) { _, scheme in
            if !playerSession.prefersLightStatusBar {
                lastSystemColorScheme = scheme
            }
        }
        .task {
            coordinator.updateScene(sceneId, phase: scenePhase, engine: engine)
            coordinator.startIfNeeded(engine: engine)
        }
        .onChange(of: scenePhase) { _, phase in
            coordinator.updateScene(sceneId, phase: phase, engine: engine)
        }
        .onDisappear {
            coordinator.removeScene(sceneId, engine: engine)
        }
        .onOpenURL { url in
            if let payload = MirrorValidation.parsePairUrl(url.absoluteString) {
                incomingPairPayload = payload
            }
        }
    }
}
