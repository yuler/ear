import Observation
import SwiftUI

public enum MergeFlightPhase: Equatable, Sendable {
    case origin
    case flying
    case settling
}

public enum CardMergePhase: Equatable, Sendable {
    case flying
    case landing
}

public struct DownloadMergeFlight: Identifiable, Equatable, Sendable {
    public var id: String { videoId }
    public let videoId: String
    public let thumbnailURL: URL?
    public let origin: CGRect
    public let target: CGRect
    public var phase: MergeFlightPhase
}

/// Captures anchor frames in the shared `"ear.library.stage"` coordinate space.
struct MergeAnchorPreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Coordinates shared-element flights from `DownloadTaskRow` thumbnails into newly landed
/// `LibraryGridCard` posters, matching `desktop/views/downloadMergeTransition.tsx`.
@MainActor
@Observable
public final class DownloadMergeCoordinator {
    public static let flightDuration: Double = 0.38
    public static let settleFadeDuration: Double = 0.12
    public static let glowDuration: Double = 0.45

    public private(set) var flights: [DownloadMergeFlight] = []
    public private(set) var cardPhases: [String: CardMergePhase] = [:]

    private var downloadFrames: [String: CGRect] = [:]
    private var cardFrames: [String: CGRect] = [:]
    private var pendingOrigins: [String: (rect: CGRect, url: URL?)] = [:]

    public init() {}

    public func updateAnchors(_ anchors: [String: CGRect]) {
        for (key, rect) in anchors {
            if key.hasPrefix("dl:") {
                downloadFrames[String(key.dropFirst(3))] = rect
            } else if key.hasPrefix("card:") {
                let videoId = String(key.dropFirst(5))
                cardFrames[videoId] = rect
                if let pending = pendingOrigins.removeValue(forKey: videoId) {
                    launchFlight(videoId: videoId, origin: pending.rect, target: rect, url: pending.url)
                }
            }
        }
    }

    public func captureBeforeMerge(task: DownloadTaskItem) {
        guard let origin = downloadFrames[task.videoId],
              origin.width > 0, origin.height > 0 else {
            return
        }
        let url = URL(string: task.thumbnailUrl)
        if let target = cardFrames[task.videoId], target.width > 0, target.height > 0 {
            launchFlight(videoId: task.videoId, origin: origin, target: target, url: url)
        } else {
            pendingOrigins[task.videoId] = (rect: origin, url: url)
            cardPhases[task.videoId] = .flying
            // Safety cleanup if target card never appears in viewport
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                if self?.pendingOrigins.removeValue(forKey: task.videoId) != nil {
                    self?.cardPhases.removeValue(forKey: task.videoId)
                }
            }
        }
    }

    private func launchFlight(videoId: String, origin: CGRect, target: CGRect, url: URL?) {
        cardPhases[videoId] = .flying
        let flight = DownloadMergeFlight(
            videoId: videoId,
            thumbnailURL: url,
            origin: origin,
            target: target,
            phase: .origin
        )
        flights.removeAll { $0.videoId == videoId }
        flights.append(flight)

        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            self.setFlightPhase(videoId: videoId, phase: .flying)

            try? await Task.sleep(nanoseconds: UInt64(Self.flightDuration * 1_000_000_000))
            self.cardPhases[videoId] = .landing
            self.setFlightPhase(videoId: videoId, phase: .settling)

            try? await Task.sleep(nanoseconds: UInt64(Self.settleFadeDuration * 1_000_000_000))
            self.flights.removeAll { $0.videoId == videoId }

            try? await Task.sleep(nanoseconds: UInt64(Self.glowDuration * 1_000_000_000))
            if self.cardPhases[videoId] == .landing {
                self.cardPhases.removeValue(forKey: videoId)
            }
        }
    }

    private func setFlightPhase(videoId: String, phase: MergeFlightPhase) {
        guard let idx = flights.firstIndex(where: { $0.videoId == videoId }) else { return }
        flights[idx].phase = phase
    }
}

/// Floating overlay rendering in-flight download thumbnails over the Library stage.
struct DownloadMergeOverlayView: View {
    let coordinator: DownloadMergeCoordinator

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(coordinator.flights) { flight in
                let isAtTarget = flight.phase == .flying || flight.phase == .settling
                let rect = isAtTarget ? flight.target : flight.origin
                let radius: CGFloat = isAtTarget ? 10 : 8

                PosterThumbnailView(url: flight.thumbnailURL, cornerRadius: radius)
                    .frame(width: rect.width, height: rect.height)
                    .shadow(
                        color: Color.black.opacity(flight.phase == .flying ? 0.42 : 0.22),
                        radius: flight.phase == .flying ? 18 : 6,
                        y: flight.phase == .flying ? 10 : 3
                    )
                    .opacity(flight.phase == .settling ? 0 : 1)
                    .position(x: rect.midX, y: rect.midY)
                    .animation(
                        flight.phase == .flying
                            ? .timingCurve(0.22, 1, 0.36, 1, duration: DownloadMergeCoordinator.flightDuration)
                            : (flight.phase == .settling
                                ? .easeOut(duration: DownloadMergeCoordinator.settleFadeDuration)
                                : nil),
                        value: flight.phase
                    )
            }
        }
        .allowsHitTesting(false)
    }
}
