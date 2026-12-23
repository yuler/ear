import UIKit
import XCTest
@testable import Ear

final class IconAssetsTests: XCTestCase {
    func testLanguagesSVGAssetLoadsAsTemplate() {
        let image = UIImage(named: "languages", in: .main, with: nil)
        XCTAssertNotNil(image, "Expected languages.svg imageset in Assets.xcassets to load")
        XCTAssertEqual(image?.renderingMode, .alwaysTemplate)
    }
}
