import Observation
import SwiftUI

enum PlayerMorphMode: Equatable {
    case miniPlayer
    case sourceCard(CGRect)
    case fadeOut
}

@MainActor
@Observable
final class PlayerPresentationCoordinator {
    var selectedVideoId: String?
    var collapseProgress: CGFloat = 0
    var morphMode: PlayerMorphMode = .miniPlayer
    /// Live-measured global frame of the mini-player slot inside `NavigationStack`,
    /// accounting for iOS 26's bottom `.searchable` bar.
    var miniPlayerTargetFrame: CGRect?
    /// True once the expand spring has settled; false from the start of a dismiss.
    /// Gates the deferred studio pane mount, deferred media load, and the dark status bar.
    var isSettled = false
    let pullDown = PlayerPullDownState()

    /// Roughly when the 0.36–0.38s expand spring has visually settled.
    nonisolated static let settleDelay: Duration = .milliseconds(360)

    var isOverlayVisible: Bool { selectedVideoId != nil }

    var effectiveCollapseProgress: CGFloat {
        PlayerMorphTransitionMath.clamp01(max(collapseProgress, pullDown.collapseProgress))
    }

    var miniPlayerBarOpacity: Double {
        guard isOverlayVisible else { return 1 }
        guard case .miniPlayer = morphMode else { return 0 }
        return PlayerMorphTransitionMath.miniBarRevealOpacity(progress: effectiveCollapseProgress)
    }

    private var transitionGeneration: Int = 0
    private var dismissTask: Task<Void, Never>?
    private var lastSourceFrame: CGRect?
    private var preferSourceCardOnDismiss = false

    func updateMiniPlayerTargetFrame(_ rect: CGRect) {
        guard rect.width > 40, rect.height > 20,
              rect.origin.x.isFinite, rect.origin.y.isFinite else {
            return
        }
        if let current = miniPlayerTargetFrame,
           abs(current.minX - rect.minX) < 0.5,
           abs(current.minY - rect.minY) < 0.5,
           abs(current.width - rect.width) < 0.5,
           abs(current.height - rect.height) < 0.5 {
            return
        }
        miniPlayerTargetFrame = rect
    }

    private var resolvedDismissMorphMode: PlayerMorphMode {
        if preferSourceCardOnDismiss {
            if let frame = lastSourceFrame {
                return .sourceCard(frame)
            }
            return .fadeOut
        }
        return .miniPlayer
    }

    func present(
        videoId: String,
        fromMiniPlayer: Bool,
        sourceFrame: CGRect? = nil,
        preferSourceCardOnDismiss: Bool = false,
        session: PlayerSession
    ) {
        transitionGeneration += 1
        let gen = transitionGeneration
        dismissTask?.cancel()
        pullDown.resetImmediate()

        let validSourceFrame: CGRect? = {
            guard let frame = sourceFrame, frame.width > 20, frame.height > 20 else { return nil }
            return frame
        }()
        self.preferSourceCardOnDismiss = preferSourceCardOnDismiss
        if let validSourceFrame {
            self.lastSourceFrame = validSourceFrame
        } else if fromMiniPlayer {
            self.lastSourceFrame = nil
        }

        if selectedVideoId == videoId {
            session.isDetailPresented = true
            morphMode = fromMiniPlayer ? .miniPlayer : (validSourceFrame.map(PlayerMorphMode.sourceCard) ?? .miniPlayer)
            withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                collapseProgress = 0
            }
            scheduleSettle(gen: gen)
            return
        }

        // Switching directly to another video while player is already open: no bounce transition.
        if selectedVideoId != nil && collapseProgress < 0.05 {
            selectedVideoId = videoId
            collapseProgress = 0
            morphMode = resolvedDismissMorphMode
            isSettled = true
            return
        }

        if fromMiniPlayer {
            morphMode = .miniPlayer
            collapseProgress = 1.0
        } else if let frame = validSourceFrame {
            morphMode = .sourceCard(frame)
            collapseProgress = 1.0
        } else {
            morphMode = .miniPlayer
            collapseProgress = 0.28
        }

        isSettled = false
        selectedVideoId = videoId
        DispatchQueue.main.async { [weak self] in
            guard let self, self.transitionGeneration == gen else { return }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) {
                self.collapseProgress = 0
            }
        }
        scheduleSettle(gen: gen)
    }

    private func scheduleSettle(gen: Int) {
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.settleDelay)
            guard let self, !Task.isCancelled, self.transitionGeneration == gen else { return }
            if self.collapseProgress < 0.01 {
                self.morphMode = self.resolvedDismissMorphMode
                self.isSettled = true
            }
        }
    }

    func dismissToMiniPlayer(session: PlayerSession) {
        guard let videoId = selectedVideoId else { return }
        transitionGeneration += 1
        let gen = transitionGeneration
        dismissTask?.cancel()

        session.handleDetailDismissed(for: videoId)

        let startProgress = max(collapseProgress, pullDown.collapseProgress)
        morphMode = resolvedDismissMorphMode
        collapseProgress = startProgress
        pullDown.isDragging = false
        isSettled = false

        // Animate both collapseProgress -> 1.0 and residual drag offsets -> 0 in the same spring
        // so releasing an interactive swipe never snaps horizontally.
        withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
            collapseProgress = 1.0
            pullDown.collapseProgress = 0
            pullDown.offset = 0
            pullDown.horizontalOffset = 0
        }

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(360))
            guard let self, !Task.isCancelled, self.transitionGeneration == gen else { return }
            self.pullDown.resetImmediate()
            self.selectedVideoId = nil
            self.collapseProgress = 0
            self.lastSourceFrame = nil
            self.preferSourceCardOnDismiss = false
        }
    }
}

struct PlayerOverlayContainer<Content: View>: View {
    let collapseProgress: CGFloat
    let morphMode: PlayerMorphMode
    let miniPlayerTargetFrame: CGRect?
    let pullDown: PlayerPullDownState
    let isRegularWidth: Bool
    /// Params: safe-area insets, edge-to-edge screen size, progress, is mini-player morph, card origin.
    @ViewBuilder let content: (EdgeInsets, CGSize, CGFloat, Bool, CGPoint) -> Content

    var body: some View {
        // Read safe-area insets synchronously from a non-interactive outer GeometryReader, while the
        // interactive overlay itself lives inside an edge-to-edge `.ignoresSafeArea()` GeometryReader
        // so hit-testing bounds always match the full screen across rotations and status bar changes.
        GeometryReader { safeGeo in
            let insets = safeGeo.safeAreaInsets
            Color.clear
                .overlay {
                    GeometryReader { fullGeo in
                        let p = PlayerMorphTransitionMath.clamp01(max(collapseProgress, pullDown.collapseProgress))
                        let fullW = max(1, fullGeo.size.width)
                        let fullH = max(1, fullGeo.size.height)
                        let screenSize = CGSize(width: fullW, height: fullH)
                        let globalOrigin = fullGeo.frame(in: .global).origin

                        let isFadeOut: Bool = {
                            if case .fadeOut = morphMode { return true }
                            return false
                        }()
                        let isMiniPlayerMorph: Bool = {
                            if case .miniPlayer = morphMode { return true }
                            return false
                        }()
                        let targetRect: CGRect? = {
                            switch morphMode {
                            case .miniPlayer:
                                let localMeasured = miniPlayerTargetFrame.map {
                                    $0.offsetBy(dx: -globalOrigin.x, dy: -globalOrigin.y)
                                }
                                return PlayerMorphTransitionMath.resolveMiniBarTargetRect(
                                    measuredFrame: localMeasured,
                                    screenSize: screenSize,
                                    safeAreaInsets: insets,
                                    isRegularWidth: isRegularWidth
                                )
                            case .sourceCard(let rect):
                                return rect.offsetBy(dx: -globalOrigin.x, dy: -globalOrigin.y)
                            case .fadeOut:
                                return nil
                            }
                        }()
                        let targetCornerRadius: CGFloat? = {
                            switch morphMode {
                            case .miniPlayer:
                                return PlayerMorphTransitionMath.miniBarCornerRadius
                            case .sourceCard:
                                return PlayerMorphTransitionMath.sourceCardCornerRadius
                            case .fadeOut:
                                return 0
                            }
                        }()
                        let card = PlayerMorphTransitionMath.cardGeometry(
                            progress: isFadeOut ? 0 : p,
                            screenSize: screenSize,
                            safeAreaInsets: insets,
                            isRegularWidth: isRegularWidth,
                            targetRect: targetRect,
                            targetCornerRadius: targetCornerRadius,
                            horizontalDragOffset: isFadeOut ? 0 : pullDown.horizontalOffset
                        )

                        ZStack(alignment: .topLeading) {
                            Color.black
                                .opacity(isFadeOut ? Double(1.0 - p) * 0.44 : card.scrimOpacity)
                                .frame(width: fullW, height: fullH)
                                .allowsHitTesting(false)

                            // The card itself is transparent (no clip/stroke/shadow per frame): the content pins its
                            // backdrop + studio pane in place via `card.rect.origin`, so only the video stage travels.
                            content(insets, screenSize, isFadeOut ? 0 : p, isMiniPlayerMorph, card.rect.origin)
                                .frame(width: card.rect.width, height: card.rect.height, alignment: .topLeading)
                                .offset(x: card.rect.minX, y: card.rect.minY)
                                .opacity(isFadeOut ? Double(1.0 - p) : 1)
                        }
                        .frame(width: fullW, height: fullH, alignment: .topLeading)
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(collapseProgress < 0.5)
        }
    }
}

/// Invisible slot anchor inside `NavigationStack` that measures `MiniPlayerBarView`'s exact global
/// frame (including iOS 26's bottom `.searchable` bar) even before the mini-player mounts.
struct MiniPlayerSlotAnchor: View {
    let isRegularWidth: Bool
    let isSearchPresented: Bool
    let onFrameChange: (CGRect) -> Void

    var body: some View {
        Color.clear
            .frame(maxWidth: isRegularWidth ? PlayerMorphTransitionMath.miniBarMaxWidth : .infinity)
            .frame(height: PlayerMorphTransitionMath.miniBarHeight)
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .global)
                    Color.clear
                        .onAppear {
                            if !isSearchPresented {
                                onFrameChange(frame)
                            }
                        }
                        .onChange(of: frame) { _, newFrame in
                            if !isSearchPresented {
                                onFrameChange(newFrame)
                            }
                        }
                        .onChange(of: isSearchPresented) { _, presented in
                            if !presented {
                                onFrameChange(frame)
                            }
                        }
                }
            }
            .padding(.horizontal, PlayerMorphTransitionMath.miniBarHorizontalPadding)
            .padding(.bottom, PlayerMorphTransitionMath.miniBarBottomPadding)
            .allowsHitTesting(false)
    }
}

/// Isolates high-frequency `miniPlayerBarOpacity` / `pullDown.collapseProgress` reads from
/// `LibraryView.body` so dragging the player never re-diffs the Home `NavigationStack` and list.
struct MiniPlayerPresentationHost: View {
    let presentation: PlayerPresentationCoordinator
    let session: PlayerSession
    let theme: EarTheme
    let copy: AppCopy
    let isRegularWidth: Bool
    let onExpand: () -> Void
    let onClose: () -> Void

    var body: some View {
        MiniPlayerBarView(
            session: session,
            theme: theme,
            copy: copy,
            onExpand: onExpand,
            onClose: onClose
        )
        .frame(maxWidth: isRegularWidth ? 460 : .infinity)
        .opacity(presentation.miniPlayerBarOpacity)
        .allowsHitTesting(!presentation.isOverlayVisible)
    }
}

/// Isolates `collapseProgress`, `morphMode`, and `isSettled` observation from `LibraryView.body`.
struct PlayerOverlayPresentationHost: View {
    let videoId: String
    let presentation: PlayerPresentationCoordinator
    let engine: MirrorEngine
    let playerSession: PlayerSession
    let isRegularWidth: Bool
    let colorScheme: ColorScheme
    let onToast: (String) -> Void

    var body: some View {
        PlayerOverlayContainer(
            collapseProgress: presentation.collapseProgress,
            morphMode: presentation.morphMode,
            miniPlayerTargetFrame: presentation.miniPlayerTargetFrame,
            pullDown: presentation.pullDown,
            isRegularWidth: isRegularWidth
        ) { safeInsets, fullScreenSize, morphProgress, isMiniPlayerMorph, cardOrigin in
            VideoDetailView(
                videoId: videoId,
                engine: engine,
                session: playerSession,
                pullDown: presentation.pullDown,
                safeAreaInsets: safeInsets,
                fullScreenSize: fullScreenSize,
                morphProgress: morphProgress,
                isMiniPlayerMorph: isMiniPlayerMorph,
                cardOrigin: cardOrigin,
                isSettled: presentation.isSettled,
                appColorScheme: colorScheme,
                onSelectVideo: { nextVideoId in
                    presentation.present(videoId: nextVideoId, fromMiniPlayer: false, session: playerSession)
                },
                onDismiss: { presentation.dismissToMiniPlayer(session: playerSession) },
                onToast: onToast
            )
        }
    }
}
