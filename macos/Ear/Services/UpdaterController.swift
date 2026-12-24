import Combine
import Foundation
import Observation
import Sparkle

/// Resolved Sparkle 2 updater configuration from `Info.plist` and process environment.
public struct UpdaterConfiguration: Equatable, Sendable {
    public let feedURL: String?
    public let publicEDKey: String?
    public let isRunningTests: Bool

    public init(feedURL: String?, publicEDKey: String?, isRunningTests: Bool) {
        self.feedURL = feedURL
        self.publicEDKey = publicEDKey
        self.isRunningTests = isRunningTests
    }

    /// Only start Sparkle when running outside XCTest with a non-empty EdDSA public key and HTTPS feed URL.
    public var shouldStartUpdater: Bool {
        guard !isRunningTests else { return false }
        guard let key = publicEDKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty,
              !key.hasPrefix("$(") else {
            return false
        }
        guard let feed = feedURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !feed.isEmpty,
              let url = URL(string: feed),
              url.scheme?.lowercased() == "https",
              url.host != nil else {
            return false
        }
        return true
    }

    public static func from(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> UpdaterConfiguration {
        UpdaterConfiguration(
            feedURL: bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String,
            publicEDKey: bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
            isRunningTests: environment["XCTestConfigurationFilePath"] != nil
        )
    }
}

/// Thin SwiftUI-observable wrapper around Sparkle 2's `SPUStandardUpdaterController`.
///
/// Stays inert in local unsigned dev builds (where `SUPublicEDKey` is empty) and during `XCTest` runs.
@MainActor
@Observable
public final class UpdaterController {
    public private(set) var isAvailable: Bool
    public private(set) var canCheckForUpdates: Bool
    /// Only becomes `true` when Sparkle actually discovers a newer valid update.
    public private(set) var hasAvailableUpdate: Bool = false

    public var automaticallyChecksForUpdates: Bool {
        didSet {
            guard isAvailable, let updater = controller?.updater else { return }
            if updater.automaticallyChecksForUpdates != automaticallyChecksForUpdates {
                updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
            }
        }
    }

    private let controller: SPUStandardUpdaterController?
    private let delegateProxy: UpdaterDelegateProxy?
    private var canCheckCancellable: AnyCancellable?

    public init(configuration: UpdaterConfiguration = .from()) {
        if configuration.shouldStartUpdater {
            let proxy = UpdaterDelegateProxy()
            let spu = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: proxy,
                userDriverDelegate: nil
            )
            self.delegateProxy = proxy
            self.controller = spu
            self.isAvailable = true
            self.canCheckForUpdates = spu.updater.canCheckForUpdates
            self.automaticallyChecksForUpdates = spu.updater.automaticallyChecksForUpdates
            proxy.onUpdateAvailabilityChanged = { [weak self] available in
                Task { @MainActor in
                    self?.hasAvailableUpdate = available
                }
            }
            self.canCheckCancellable = spu.updater
                .publisher(for: \.canCheckForUpdates)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] value in
                    self?.canCheckForUpdates = value
                }
        } else {
            self.delegateProxy = nil
            self.controller = nil
            self.isAvailable = false
            self.canCheckForUpdates = false
            self.automaticallyChecksForUpdates = false
        }
    }

    public func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}

private final class UpdaterDelegateProxy: NSObject, SPUUpdaterDelegate {
    var onUpdateAvailabilityChanged: ((Bool) -> Void)?

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        onUpdateAvailabilityChanged?(true)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        onUpdateAvailabilityChanged?(false)
    }
}
