import SwiftUI

/// Desktop-matched SVG icon registry (`desktop/ui/Icon.tsx`).
/// Backed by vector template assets in `Assets.xcassets/Icons/ear-icon-*.imageset`.
public enum EarIconName: String, CaseIterable, Sendable {
    case bookmark
    case cast
    case check
    case checkSquare = "check-square"
    case chevronLeft = "chevron-left"
    case chevronRight = "chevron-right"
    case clipboard
    case compass
    case download
    case ear
    case eye
    case eyeOff = "eye-off"
    case film
    case folder
    case headphones
    case helpCircle = "help-circle"
    case keyboard
    case languages
    case layoutSide = "layout-side"
    case layoutStacked = "layout-stacked"
    case link
    case listChecks = "list-checks"
    case loader
    case move
    case music
    case pause
    case play
    case `repeat`
    case search
    case sentencePause = "sentence-pause"
    case settings
    case skipBack = "skip-back"
    case skipForward = "skip-forward"
    case sliders
    case smartphone
    case sparkles
    case star
    case subtitles
    case subtitleBlock = "subtitle-block"
    case terminal
    case trash
    case videoLandscape = "video-landscape"
    case videoPortrait = "video-portrait"
    case volume
    case volumeX = "volume-x"
    case x

    public var assetName: String {
        "ear-icon-\(rawValue)"
    }
}

/// Renders a tintable Desktop SVG icon at the given point size.
public struct EarIcon: View {
    public let name: EarIconName
    public var size: CGFloat

    public init(_ name: EarIconName, size: CGFloat = 15) {
        self.name = name
        self.size = size
    }

    public var body: some View {
        Image(name.assetName)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
