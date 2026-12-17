import XCTest
@testable import Ear

final class UpdaterControllerTests: XCTestCase {
    func testConfigurationDisablesUpdaterDuringTests() {
        let config = UpdaterConfiguration(
            feedURL: "https://github.com/yuler/ear/releases/download/macos-appcast/appcast.xml",
            publicEDKey: "dGVzdC1wdWJsaWMta2V5",
            isRunningTests: true
        )
        XCTAssertFalse(config.shouldStartUpdater)
    }

    func testConfigurationDisablesUpdaterWhenPublicKeyMissingOrUnexpanded() {
        let emptyKey = UpdaterConfiguration(
            feedURL: "https://github.com/yuler/ear/releases/download/macos-appcast/appcast.xml",
            publicEDKey: "   ",
            isRunningTests: false
        )
        XCTAssertFalse(emptyKey.shouldStartUpdater)

        let unexpandedKey = UpdaterConfiguration(
            feedURL: "https://github.com/yuler/ear/releases/download/macos-appcast/appcast.xml",
            publicEDKey: "$(SPARKLE_PUBLIC_ED_KEY)",
            isRunningTests: false
        )
        XCTAssertFalse(unexpandedKey.shouldStartUpdater)

        let nilKey = UpdaterConfiguration(
            feedURL: "https://github.com/yuler/ear/releases/download/macos-appcast/appcast.xml",
            publicEDKey: nil,
            isRunningTests: false
        )
        XCTAssertFalse(nilKey.shouldStartUpdater)
    }

    func testConfigurationRequiresHTTPSFeedURL() {
        let httpFeed = UpdaterConfiguration(
            feedURL: "http://example.com/appcast.xml",
            publicEDKey: "dGVzdC1wdWJsaWMta2V5",
            isRunningTests: false
        )
        XCTAssertFalse(httpFeed.shouldStartUpdater)

        let emptyFeed = UpdaterConfiguration(
            feedURL: "",
            publicEDKey: "dGVzdC1wdWJsaWMta2V5",
            isRunningTests: false
        )
        XCTAssertFalse(emptyFeed.shouldStartUpdater)
    }

    func testConfigurationEnablesUpdaterWhenValidOutsideTests() {
        let config = UpdaterConfiguration(
            feedURL: "https://github.com/yuler/ear/releases/download/macos-appcast/appcast.xml",
            publicEDKey: "dGVzdC1wdWJsaWMta2V5",
            isRunningTests: false
        )
        XCTAssertTrue(config.shouldStartUpdater)
    }

    func testBundleInfoPlistHasAppcastFeedURL() {
        let feedURL = Self.hostAppBundle.object(forInfoDictionaryKey: "SUFeedURL") as? String
        XCTAssertEqual(
            feedURL,
            "https://github.com/yuler/ear/releases/download/macos-appcast/appcast.xml"
        )
    }

    private static var hostAppBundle: Bundle {
        if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil {
            return .main
        }
        let classBundle = Bundle(for: UpdaterController.self)
        if classBundle.object(forInfoDictionaryKey: "SUFeedURL") != nil {
            return classBundle
        }
        // When launched directly via `xctest` in headless CI, `Bundle.main` is `xctest`
        // while the test bundle lives at `Ear.app/Contents/PlugIns/EarTests.xctest`.
        let appURL = Bundle(for: UpdaterControllerTests.self).bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return Bundle(url: appURL) ?? .main
    }

    @MainActor
    func testUpdaterControllerStaysInertInTests() {
        let controller = UpdaterController()
        XCTAssertFalse(controller.isAvailable)
        XCTAssertFalse(controller.canCheckForUpdates)
        XCTAssertFalse(controller.automaticallyChecksForUpdates)
        // Must be a safe no-op when Sparkle is not started.
        controller.checkForUpdates()
    }
}
