import Observation
import SwiftUI

public enum ToastKind: Sendable {
    case info
    case error
}

public struct ToastMessage: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let kind: ToastKind

    public init(id: UUID = UUID(), text: String, kind: ToastKind = .info) {
        self.id = id
        self.text = text
        self.kind = kind
    }
}

/// Bottom-centered auto-dismissing toast queue matching `desktop/ui/Toast.tsx`.
@MainActor
@Observable
public final class ToastCenter {
    public static let shared = ToastCenter()

    public private(set) var current: ToastMessage?
    private var dismissTask: Task<Void, Never>?

    public init() {}

    public func show(_ text: String, kind: ToastKind = .info) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        dismissTask?.cancel()
        let msg = ToastMessage(text: trimmed, kind: kind)
        current = msg
        let delay: UInt64 = kind == .error ? 8_000_000_000 : 4_000_000_000
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            if self?.current?.id == msg.id {
                self?.current = nil
            }
        }
    }

    public func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        current = nil
    }
}

/// Bottom-centered overlay rendering the active toast (`desktop/ui/Toast.tsx`).
struct ToastHostView: View {
    @Environment(\.colorScheme) private var colorScheme
    let toastCenter: ToastCenter

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        VStack {
            Spacer()
            if let toast = toastCenter.current {
                HStack(spacing: 10) {
                    Circle()
                        .fill(toast.kind == .error ? theme.danger : theme.brand)
                        .frame(width: 7, height: 7)

                    Text(toast.text)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.foreground)
                        .lineLimit(2)

                    Button {
                        toastCenter.dismiss()
                    } label: {
                        EarIcon(.x, size: 12)
                            .foregroundStyle(theme.muted)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.popover)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            toast.kind == .error ? theme.danger.opacity(0.45) : theme.line,
                            lineWidth: 1
                        )
                )
                .shadow(color: theme.shadow, radius: 14, y: 6)
                .padding(.bottom, 22)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.18), value: toastCenter.current?.id)
        .allowsHitTesting(toastCenter.current != nil)
    }
}
