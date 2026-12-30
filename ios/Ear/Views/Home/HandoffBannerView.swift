import SwiftUI

struct HandoffBannerView: View {
    let sessions: [NowPlayingPresence]
    let isVideoReadyLocally: (String) -> Bool
    let theme: EarTheme
    let copy: AppCopy
    let onContinue: (NowPlayingPresence) -> Void
    var onOpenRemote: ((String) -> Void)? = nil

    var body: some View {
        VStack(spacing: 8) {
            ForEach(sessions.prefix(2)) { session in
                HandoffSessionRow(
                    session: session,
                    isLocalReady: isVideoReadyLocally(session.videoId),
                    theme: theme,
                    copy: copy,
                    onContinue: { onContinue(session) },
                    onOpenRemote: onOpenRemote.map { handler in
                        { handler(session.deviceId) }
                    }
                )
            }
        }
    }
}

private struct HandoffSessionRow: View {
    let session: NowPlayingPresence
    let isLocalReady: Bool
    let theme: EarTheme
    let copy: AppCopy
    let onContinue: () -> Void
    let onOpenRemote: (() -> Void)?

    private var deviceSymbol: String {
        let lower = session.deviceName.lowercased()
        if session.role == .hub {
            if lower.contains("imac") || lower.contains("studio") || lower.contains("mini") || lower.contains("pro") && !lower.contains("macbook") {
                return "desktopcomputer"
            }
            return "laptopcomputer"
        }
        if lower.contains("ipad") {
            return "ipad"
        }
        return "iphone"
    }

    private var statusText: String {
        if session.isPlaying {
            return copy.handoffPlayingOn(session.deviceName)
        }
        return copy.handoffPausedOn(session.deviceName)
    }

    private var positionText: String {
        StudyStateMerge.formatPlaybackPosition(session.positionSec)
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.brandSoft)
                    .frame(width: 38, height: 38)
                    .overlay {
                        Image(systemName: deviceSymbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.brand)
                    }

                Circle()
                    .fill(session.isPlaying ? Color.green : theme.amber)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(theme.card, lineWidth: 1.5))
                    .offset(x: 2, y: 2)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(statusText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.brand)
                        .lineLimit(1)

                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)

                    Text(positionText)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    if !isLocalReady {
                        Text(copy.handoffStreamBadge)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.brand)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(theme.brandSoft, in: Capsule())
                    }
                }

                Text(session.title.isEmpty ? session.videoId : session.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onOpenRemote {
                Button(action: onOpenRemote) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.brand)
                        .frame(width: 30, height: 30)
                        .background(theme.brandSoft, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.remoteControlAction)
            }

            Button(action: onContinue) {
                HStack(spacing: 4) {
                    Image(systemName: isLocalReady ? "play.fill" : "dot.radiowaves.left.and.right")
                        .font(.caption2.weight(.bold))
                    Text(copy.handoffContinue)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(theme.brand, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(theme.brand.opacity(theme.isDark ? 0.35 : 0.22), lineWidth: 0.75)
        )
    }
}
