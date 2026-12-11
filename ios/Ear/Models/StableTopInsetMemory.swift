import CoreGraphics

/// Remembers the largest top safe-area inset seen for the current container size.
/// Home-button iPhones and some iPads drop the top inset (e.g. 20 -> 0) when the status bar hides;
/// resolving against the remembered maximum keeps the player layout from jumping.
/// A size change (rotation, split view resize) starts a fresh measurement.
struct StableTopInsetMemory: Equatable {
    private(set) var size: CGSize = .zero
    private(set) var maxTop: CGFloat = 0

    mutating func record(top: CGFloat, size newSize: CGSize) {
        let clamped = max(0, top)
        if newSize != size {
            size = newSize
            maxTop = clamped
        } else {
            maxTop = max(maxTop, clamped)
        }
    }

    func resolvedTop(current: CGFloat, size currentSize: CGSize) -> CGFloat {
        let clamped = max(0, current)
        guard currentSize == size else { return clamped }
        return max(clamped, maxTop)
    }
}
