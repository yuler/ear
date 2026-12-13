import Observation
import SwiftUI
import UIKit

/// Pure math for the video-stage vertical pull-down-to-dismiss gesture.
public enum PlayerPullDownDismissMath {
    public static let edgeExclusionWidth: CGFloat = 28
    public static let dismissDistanceThreshold: CGFloat = 84
    public static let dismissPredictedThreshold: CGFloat = 150
    public static let verticalDominanceRatio: CGFloat = 1.3

    public static func shouldAcceptStart(locationX: CGFloat) -> Bool {
        locationX >= edgeExclusionWidth
    }

    public static func shouldAcceptStart(location: CGPoint, excluding excludedFrames: [CGRect] = []) -> Bool {
        shouldAcceptStart(locationX: location.x) && !excludedFrames.contains { $0.contains(location) }
    }

    public static func isVerticalPullDown(translation: CGSize) -> Bool {
        translation.height > 0 && translation.height >= abs(translation.width) * verticalDominanceRatio
    }

    public static func visualOffset(for translationY: CGFloat) -> CGFloat {
        let clamped = max(0, translationY)
        if clamped <= 120 {
            return clamped
        }
        return 120 + (clamped - 120) * 0.45
    }

    public static func visualScale(for offsetY: CGFloat) -> CGFloat {
        max(0.92, 1.0 - (max(0, offsetY) / 1400.0))
    }

    public static func shouldDismiss(translationY: CGFloat, predictedEndTranslationY: CGFloat) -> Bool {
        translationY >= dismissDistanceThreshold || predictedEndTranslationY >= dismissPredictedThreshold
    }

    public static func isLeftEdgeSwipeStart(locationX: CGFloat) -> Bool {
        locationX >= 0 && locationX <= edgeExclusionWidth
    }

    public static func isHorizontalRightSwipe(translation: CGSize) -> Bool {
        translation.width > 0 && translation.width >= abs(translation.height) * verticalDominanceRatio
    }

    public static func shouldDismissEdgeSwipe(translationX: CGFloat, predictedEndTranslationX: CGFloat) -> Bool {
        translationX >= dismissDistanceThreshold || predictedEndTranslationX >= dismissPredictedThreshold
    }

    /// Maps an interactive drag distance (pull-down or left-edge swipe) into a 0...0.95 collapse progress.
    /// Tracks 1:1 through 0.8 and gently damps above 0.8 so the gesture never hits a hard wall mid-screen.
    public static func interactiveProgress(for distance: CGFloat, travelDistance: CGFloat = 320) -> CGFloat {
        guard travelDistance > 0 else { return 0 }
        let clamped = max(0, distance)
        let raw = clamped / travelDistance
        if raw <= 0.8 {
            return raw
        }
        return min(0.95, 0.8 + (raw - 0.8) * 0.25)
    }

    /// Offset required to align a full-bleed child inside a safe-area-inset GeometryReader
    /// (whose origin sits at `(insets.leading, insets.top)`) to screen `(0, 0)`.
    public static func edgeToEdgeOffset(for insets: EdgeInsets) -> CGSize {
        CGSize(width: -insets.leading, height: -insets.top)
    }
}

@MainActor
@Observable
final class PlayerPullDownState {
    var offset: CGFloat = 0
    var horizontalOffset: CGFloat = 0
    var collapseProgress: CGFloat = 0
    var isDragging: Bool = false
    private var hapticFired = false

    func handleChanged(_ translationY: CGFloat) {
        isDragging = true
        offset = PlayerPullDownDismissMath.visualOffset(for: translationY)
        horizontalOffset = 0
        collapseProgress = PlayerPullDownDismissMath.interactiveProgress(for: offset)
        updateHaptic(reachedThreshold: translationY >= PlayerPullDownDismissMath.dismissDistanceThreshold)
    }

    func handleEnded(translationY: CGFloat, predictedY: CGFloat, onDismiss: () -> Void) {
        hapticFired = false
        isDragging = false
        if PlayerPullDownDismissMath.shouldDismiss(
            translationY: translationY,
            predictedEndTranslationY: predictedY
        ) {
            onDismiss()
        } else {
            resetInteractive()
        }
    }

    func handleEdgeSwipeChanged(_ translationX: CGFloat) {
        isDragging = true
        let clamped = max(0, translationX)
        horizontalOffset = 0
        offset = clamped * 0.45
        collapseProgress = PlayerPullDownDismissMath.interactiveProgress(for: clamped, travelDistance: 260)
        updateHaptic(reachedThreshold: clamped >= PlayerPullDownDismissMath.dismissDistanceThreshold)
    }

    func handleEdgeSwipeEnded(translationX: CGFloat, predictedX: CGFloat, onDismiss: () -> Void) {
        hapticFired = false
        isDragging = false
        if PlayerPullDownDismissMath.shouldDismissEdgeSwipe(
            translationX: translationX,
            predictedEndTranslationX: predictedX
        ) {
            onDismiss()
        } else {
            resetInteractive()
        }
    }

    func resetInteractive() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            offset = 0
            horizontalOffset = 0
            collapseProgress = 0
        }
    }

    func resetImmediate() {
        offset = 0
        horizontalOffset = 0
        collapseProgress = 0
        isDragging = false
        hapticFired = false
    }

    private func updateHaptic(reachedThreshold: Bool) {
        if reachedThreshold {
            if !hapticFired {
                hapticFired = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        } else {
            hapticFired = false
        }
    }
}

struct PlayerDismissModifier: ViewModifier {
    let pullDown: PlayerPullDownState
    var isEnabled: Bool = true
    let onDismiss: () -> Void

    @GestureState private var isGestureActive = false
    @State private var edgeSwipeActive = false
    @State private var edgeSwipeRejected = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .updating($isGestureActive) { _, state, _ in
                        state = true
                    }
                    .onChanged { value in
                        if !edgeSwipeActive && !edgeSwipeRejected {
                            guard PlayerPullDownDismissMath.isLeftEdgeSwipeStart(locationX: value.startLocation.x),
                                  PlayerPullDownDismissMath.isHorizontalRightSwipe(translation: value.translation) else {
                                edgeSwipeRejected = true
                                return
                            }
                            edgeSwipeActive = true
                        }
                        guard edgeSwipeActive else { return }
                        pullDown.handleEdgeSwipeChanged(value.translation.width)
                    }
                    .onEnded { value in
                        defer {
                            edgeSwipeActive = false
                            edgeSwipeRejected = false
                        }
                        guard edgeSwipeActive else { return }
                        pullDown.handleEdgeSwipeEnded(
                            translationX: value.translation.width,
                            predictedX: value.predictedEndTranslation.width,
                            onDismiss: onDismiss
                        )
                    },
                including: isEnabled ? .all : .none
            )
            .onChange(of: isGestureActive) { _, active in
                // If iOS cancels the DragGesture (e.g. system edge gesture or rotation), `onEnded`
                // never fires. Reset local tracking and interactive progress so the player never locks up.
                if !active && (edgeSwipeActive || edgeSwipeRejected || pullDown.isDragging) {
                    edgeSwipeActive = false
                    edgeSwipeRejected = false
                    if pullDown.isDragging {
                        pullDown.isDragging = false
                        pullDown.resetInteractive()
                    }
                }
            }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled {
                    edgeSwipeActive = false
                    edgeSwipeRejected = false
                }
            }
    }
}

enum PlayerMorphMode: Equatable {
    case miniPlayer
    case sourceCard(CGRect)
}

@MainActor
@Observable
final class PlayerPresentationCoordinator {
    var selectedVideoId: String?
    var collapseProgress: CGFloat = 0
    var morphMode: PlayerMorphMode = .miniPlayer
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

    func present(
        videoId: String,
        fromMiniPlayer: Bool,
        sourceFrame: CGRect? = nil,
        session: PlayerSession
    ) {
        transitionGeneration += 1
        let gen = transitionGeneration
        dismissTask?.cancel()
        pullDown.resetImmediate()

        if selectedVideoId == videoId {
            session.isDetailPresented = true
            morphMode = .miniPlayer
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
            morphMode = .miniPlayer
            isSettled = true
            return
        }

        if fromMiniPlayer {
            morphMode = .miniPlayer
            collapseProgress = 1.0
        } else if let frame = sourceFrame, frame.width > 20, frame.height > 20 {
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
                self.morphMode = .miniPlayer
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
        morphMode = .miniPlayer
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
        }
    }
}

struct PlayerOverlayContainer<Content: View>: View {
    let collapseProgress: CGFloat
    let morphMode: PlayerMorphMode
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

                        let targetRect: CGRect? = {
                            switch morphMode {
                            case .miniPlayer:
                                return nil
                            case .sourceCard(let rect):
                                return rect
                            }
                        }()
                        let isMiniPlayerMorph: Bool = {
                            if case .miniPlayer = morphMode { return true }
                            return false
                        }()
                        let card = PlayerMorphTransitionMath.cardGeometry(
                            progress: p,
                            screenSize: screenSize,
                            safeAreaInsets: insets,
                            isRegularWidth: isRegularWidth,
                            targetRect: targetRect,
                            horizontalDragOffset: pullDown.horizontalOffset
                        )

                        ZStack(alignment: .topLeading) {
                            Color.black
                                .opacity(card.scrimOpacity)
                                .frame(width: fullW, height: fullH)
                                .allowsHitTesting(false)

                            // The card itself is transparent (no clip/stroke/shadow per frame): the content pins its
                            // backdrop + studio pane in place via `card.rect.origin`, so only the video stage travels.
                            content(insets, screenSize, p, isMiniPlayerMorph, card.rect.origin)
                                .frame(width: card.rect.width, height: card.rect.height, alignment: .topLeading)
                                .offset(x: card.rect.minX, y: card.rect.minY)
                        }
                        .frame(width: fullW, height: fullH, alignment: .topLeading)
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(collapseProgress < 0.5)
        }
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
