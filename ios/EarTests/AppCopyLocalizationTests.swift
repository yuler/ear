import XCTest
@testable import Ear

final class AppCopyLocalizationTests: XCTestCase {
    func testCommonStringsDifferByLanguage() {
        let zh = AppCopy(.zh)
        let en = AppCopy(.en)

        XCTAssertEqual(zh.cancel, "取消")
        XCTAssertEqual(en.cancel, "Cancel")
        XCTAssertNotEqual(zh.cancel, en.cancel)

        XCTAssertEqual(zh.recentlyTitle, "最近")
        XCTAssertEqual(en.recentlyTitle, "Recently")

        XCTAssertEqual(zh.settingsTitle, "设置")
        XCTAssertEqual(en.settingsTitle, "Settings")

        XCTAssertEqual(zh.upNextTitle, "接下来播放")
        XCTAssertEqual(en.upNextTitle, "Up Next")

        XCTAssertEqual(zh.replay, "重播")
        XCTAssertEqual(en.replay, "Replay")

        XCTAssertEqual(zh.searchLibraryPrompt, "搜索媒体库")
        XCTAssertEqual(en.searchLibraryPrompt, "Search Library")

        XCTAssertEqual(zh.bilingualMode, "双语")
        XCTAssertEqual(en.bilingualMode, "Bilingual")
        XCTAssertEqual(zh.primaryOnlyMode, "仅主语")
        XCTAssertEqual(en.primaryOnlyMode, "Primary")
        XCTAssertNotEqual(zh.toggleBilingual, en.toggleBilingual)

        XCTAssertEqual(zh.groupSection, "设备组")
        XCTAssertEqual(en.groupSection, "Group")
        XCTAssertEqual(zh.deleteFromGroup, "从设备组删除")
        XCTAssertEqual(en.deleteFromGroup, "Delete from Group")
        XCTAssertEqual(zh.groupRoleBadge(.hub), "主机")
        XCTAssertEqual(en.groupRoleBadge(.hub), "Hub")
        XCTAssertEqual(zh.endpointKindBadge(.tailscale), "Tailscale")
        XCTAssertEqual(en.endpointKindBadge(.lan), "LAN")

        XCTAssertEqual(zh.handoffContinue, "接续播放")
        XCTAssertEqual(en.handoffContinue, "Continue")
        XCTAssertEqual(zh.handoffStreamBadge, "边播边下")
        XCTAssertEqual(en.handoffStreamBadge, "Stream")
        XCTAssertEqual(zh.syncedFromNotice(deviceName: "Mac", timeText: "03:42"), "已从 Mac 同步进度 (03:42)")
        XCTAssertEqual(en.syncedFromNotice(deviceName: "Mac", timeText: "03:42"), "Synced from Mac (03:42)")

        XCTAssertEqual(zh.groupInviteAction, "邀请设备加入组")
        XCTAssertEqual(en.groupInviteAction, "Invite Device to Group")
        XCTAssertEqual(zh.peerLibraryOpenBanner("iPad"), "在 iPad 上打开 Ear 即可开始互传")
        XCTAssertEqual(en.peerLibraryOpenBanner("iPad"), "Open Ear on iPad to start transfer")
        XCTAssertEqual(zh.peerLibraryPullAction, "拉取")
        XCTAssertEqual(en.peerLibraryPullAction, "Pull")

        XCTAssertEqual(zh.remoteControlTitle, "远程遥控")
        XCTAssertEqual(en.remoteControlTitle, "Remote Control")
        XCTAssertEqual(zh.remoteControlAction, "遥控")
        XCTAssertEqual(en.remoteControlAction, "Remote")
        XCTAssertEqual(zh.remoteABLoop, "单句循环")
        XCTAssertEqual(en.remoteABLoop, "A-B Loop")
        XCTAssertEqual(zh.remotePushToDevice("Mac"), "推送到 Mac")
        XCTAssertEqual(en.remotePushToDevice("Mac"), "Push to Mac")
        XCTAssertEqual(zh.remoteIdleOnDevice("iPad"), "iPad 当前未在播放")
        XCTAssertEqual(en.remoteIdleOnDevice("iPad"), "Nothing playing on iPad")
    }

    func testFormattedStringsInterpolate() {
        let zh = AppCopy(.zh)
        let en = AppCopy(.en)

        XCTAssertEqual(zh.selectedCountLabel(3), "已选 3")
        XCTAssertEqual(en.selectedCountLabel(3), "3 Selected")
        XCTAssertEqual(zh.toastPaired("Studio"), "已配对 Studio")
        XCTAssertEqual(en.toastPaired("Studio"), "Paired with Studio")
    }

    func testLanguageBundlesResolveIndependentlyOfSystemLocale() {
        // Regression: String(localized:locale:) ignored dynamic keys and always
        // returned the runner/system language. Bundle.lproj lookup must win.
        XCTAssertEqual(LanguageManager.string("cancel", language: .zh), "取消")
        XCTAssertEqual(LanguageManager.string("cancel", language: .en), "Cancel")
    }

    func testLanguageDisplayNames() {
        XCTAssertEqual(AppLanguage.zh.displayName, "中文")
        XCTAssertEqual(AppLanguage.en.displayName, "English")
    }
}
