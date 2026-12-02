import SwiftUI

struct LibraryToastMessage: Equatable, Identifiable {
    let id = UUID()
    let text: String
    let undo: (() -> Void)?

    static func == (lhs: LibraryToastMessage, rhs: LibraryToastMessage) -> Bool {
        lhs.id == rhs.id
    }
}

struct LibraryToastBanner: View {
    let message: LibraryToastMessage
    let undoLabel: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message.text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 8)
            if message.undo != nil {
                Button(undoLabel, action: onUndo)
                    .font(.footnote.weight(.bold))
                    .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

struct LibrarySelectionBadge: View {
    let selected: Bool
    let theme: EarTheme

    var body: some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .symbolRenderingMode(.palette)
            .foregroundStyle(
                selected ? Color.white : Color.secondary,
                selected ? theme.brand : Color.secondary.opacity(0.35)
            )
            .shadow(color: .black.opacity(selected ? 0.2 : 0), radius: 2, y: 1)
    }
}
