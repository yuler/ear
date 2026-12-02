import XCTest
@testable import Ear

final class AppCopyLocalizationTests: XCTestCase {
    func testCommonStringsDifferByLanguage() {
        let zh = AppCopy(.zh)
        let en = AppCopy(.en)

        XCTAssertEqual(zh.cancel, "取消")
        XCTAssertEqual(en.cancel, "Cancel")
        XCTAssertEqual(zh.recentlyTitle, "最近")
        XCTAssertEqual(en.recentlyTitle, "Recently")
        XCTAssertEqual(zh.settingsTitle, "设置")
        XCTAssertEqual(en.settingsTitle, "Settings")
    }

    func testFormattedStringsInterpolate() {
        let zh = AppCopy(.zh)
        let en = AppCopy(.en)

        XCTAssertEqual(zh.selectedCountLabel(3), "已选 3")
        XCTAssertEqual(en.selectedCountLabel(3), "3 Selected")
        XCTAssertEqual(zh.toastPaired("Studio"), "已配对 Studio")
        XCTAssertEqual(en.toastPaired("Studio"), "Paired with Studio")
    }

    func testLanguageDisplayNames() {
        XCTAssertEqual(AppLanguage.zh.displayName, "中文")
        XCTAssertEqual(AppLanguage.en.displayName, "English")
    }
}
