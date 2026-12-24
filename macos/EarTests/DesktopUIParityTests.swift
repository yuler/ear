import CoreGraphics
import Foundation
import XCTest
@testable import Ear

final class DesktopUIParityTests: XCTestCase {
    func testPlayerLayoutLogicPortraitAndLandscape() {
        // Portrait video on wide window -> side
        let portrait = PlayerLayoutLogic.resolvedLayout(
            override: nil,
            previous: .stacked,
            mediaAspect: 9.0 / 16.0,
            windowSize: CGSize(width: 1100, height: 760)
        )
        XCTAssertEqual(portrait, .side)

        // Landscape video -> stacked
        let landscape = PlayerLayoutLogic.resolvedLayout(
            override: nil,
            previous: .side,
            mediaAspect: 16.0 / 9.0,
            windowSize: CGSize(width: 1200, height: 800)
        )
        XCTAssertEqual(landscape, .stacked)

        // Manual override wins
        let overridden = PlayerLayoutLogic.resolvedLayout(
            override: .side,
            previous: .stacked,
            mediaAspect: 16.0 / 9.0,
            windowSize: CGSize(width: 1200, height: 800)
        )
        XCTAssertEqual(overridden, .side)

        // Compact thresholds
        XCTAssertTrue(PlayerLayoutLogic.isCompact(windowSize: CGSize(width: 860, height: 700)))
        XCTAssertTrue(PlayerLayoutLogic.isCompact(windowSize: CGSize(width: 1100, height: 600)))
        XCTAssertFalse(PlayerLayoutLogic.isCompact(windowSize: CGSize(width: 1200, height: 800)))
    }

    @MainActor
    func testDeviceSubtitleStatusAndNeedsSubtitles() {
        let bilingualItem = MirrorDeviceVideo(
            videoId: "abc12345678",
            title: "Test",
            hasCaptions: true,
            hasSecondaryCaptions: true,
            updatedAt: 100
        )
        XCTAssertEqual(SubtitleBackfillService.resolveStatus(for: bilingualItem, stagedMeta: nil), .bilingual)
        XCTAssertFalse(SubtitleBackfillService.needsSubtitles(for: bilingualItem, stagedMeta: nil, wantBilingual: true))

        let singleItem = MirrorDeviceVideo(
            videoId: "abc12345679",
            title: "Single",
            hasCaptions: true,
            hasSecondaryCaptions: false,
            updatedAt: 100
        )
        XCTAssertEqual(SubtitleBackfillService.resolveStatus(for: singleItem, stagedMeta: nil), .single)
        XCTAssertTrue(SubtitleBackfillService.needsSubtitles(for: singleItem, stagedMeta: nil, wantBilingual: true))
        XCTAssertFalse(SubtitleBackfillService.needsSubtitles(for: singleItem, stagedMeta: nil, wantBilingual: false))

        let staged = StagedCaptionMeta(
            videoId: "abc12345679",
            subtitleLabel: "EN",
            subtitleIsAuto: false,
            secondarySubtitleLabel: "ZH",
            secondarySubtitleIsAuto: false,
            hasCaptions: true,
            hasSecondaryCaptions: true,
            updatedAt: 200
        )
        XCTAssertEqual(SubtitleBackfillService.resolveStatus(for: singleItem, stagedMeta: staged), .pendingSync)
        XCTAssertFalse(SubtitleBackfillService.needsSubtitles(for: singleItem, stagedMeta: staged, wantBilingual: true))
    }

    @MainActor
    func testAppSettingsStarredWordsAndBlockerIntensity() {
        let suiteName = "dev.yuler.ear.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.subtitleBlockerIntensity = 150
        XCTAssertEqual(settings.subtitleBlockerIntensity, 100)
        settings.subtitleBlockerIntensity = 2
        XCTAssertEqual(settings.subtitleBlockerIntensity, 10)

        settings.setStarredWords([0: ["0:hello", "2:world"]], for: "vid12345678")
        let loaded = settings.starredWords(for: "vid12345678")
        XCTAssertEqual(loaded[0], Set(["0:hello", "2:world"]))
    }

    func testSoundEffectSynthesizesValidWAV() {
        let data = SoundEffectPlayer.synthesizeDingWAV()
        XCTAssertGreaterThan(data.count, 44)
        XCTAssertEqual(String(data: data.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: data.subdata(in: 8..<12), encoding: .ascii), "WAVE")
    }

    func testIconRegistryMatchesDesktop46Icons() {
        XCTAssertEqual(EarIconName.allCases.count, 46)
        XCTAssertEqual(EarIconName.subtitleBlock.assetName, "ear-icon-subtitle-block")
    }

    @MainActor
    func testToastCenterShowAndDismiss() {
        let center = ToastCenter()
        XCTAssertNil(center.current)
        center.show("Downloaded")
        XCTAssertEqual(center.current?.text, "Downloaded")
        center.dismiss()
        XCTAssertNil(center.current)
    }

    func testLibraryCardHelpersDesktopParity() {
        let video = LibraryEntry(
            videoId: "vid12345678",
            title: "Scared to speak English?",
            site: "YouTube",
            captionsPath: "/tmp/sub.json",
            videoPath: "/tmp/v.mp4",
            videoWidth: 1280,
            videoHeight: 720,
            quality: "720p",
            subtitleLabel: "English",
            subtitleIsAuto: false,
            sizeBytes: 9_751_756
        )
        XCTAssertFalse(LibraryCardHelpers.isAudioEntry(video))
        XCTAssertEqual(LibraryCardHelpers.videoOrientation(video), .landscape)
        XCTAssertNil(LibraryCardHelpers.subtitleIssue(video))
        XCTAssertTrue(LibraryCardHelpers.formatEntryDescription(video).hasPrefix("YouTube · 720p · "))

        let portraitAuto = LibraryEntry(
            videoId: "vid87654321",
            title: "Short clip",
            site: "YouTube",
            captionsPath: "/tmp/sub.json",
            videoPath: "/tmp/p.mp4",
            videoWidth: 720,
            videoHeight: 1280,
            quality: "720p",
            subtitleLabel: "English",
            subtitleIsAuto: true
        )
        XCTAssertEqual(LibraryCardHelpers.videoOrientation(portraitAuto), .portrait)
        XCTAssertEqual(LibraryCardHelpers.subtitleIssue(portraitAuto), .auto)

        let audioNoSub = LibraryEntry(
            videoId: "aud12345678",
            title: "Podcast",
            site: "YouTube",
            audioPath: "/tmp/a.m4a",
            quality: "M4A",
            sizeBytes: 4_400_000
        )
        XCTAssertTrue(LibraryCardHelpers.isAudioEntry(audioNoSub))
        XCTAssertNil(LibraryCardHelpers.videoOrientation(audioNoSub))
        XCTAssertEqual(LibraryCardHelpers.subtitleIssue(audioNoSub), .none)
    }
}
