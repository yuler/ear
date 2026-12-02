import SwiftUI

/// Shared gray poster placeholder + optional shimmer while a remote/local thumbnail loads.
struct LibraryThumbnailPlaceholder: View {
    let theme: EarTheme
    var isAudioOnly: Bool = false
    var isLoading: Bool = false
    var iconSize: Font = .title2

    @State private var pulse = false

    var body: some View {
        ZStack {
            theme.well

            Image(systemName: isAudioOnly ? "headphones" : "play.rectangle.fill")
                .font(iconSize)
                .foregroundStyle(theme.dim.opacity(0.85))

            if isLoading {
                LinearGradient(
                    colors: [
                        Color.white.opacity(0),
                        Color.white.opacity(theme.isDark ? 0.08 : 0.35),
                        Color.white.opacity(0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .opacity(pulse ? 1 : 0.35)
                .blendMode(.plusLighter)
            }
        }
        .onAppear {
            guard isLoading else { return }
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onChange(of: isLoading) { _, loading in
            if loading {
                withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            } else {
                pulse = false
            }
        }
    }
}
