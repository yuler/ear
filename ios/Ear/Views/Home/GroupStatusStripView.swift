import SwiftUI

struct GroupStatusStripView: View {
    let engine: MirrorEngine
    let group: GroupIdentity
    let theme: EarTheme
    let copy: AppCopy
    let onTap: () -> Void

    var body: some View {
        let routeKind = engine.activeGroupRouteKind
        let onlineCount = engine.onlineGroupMemberCount
        let totalCount = max(1, group.members.count)
        let hasOnlineHub = !engine.onlineMacIds.isEmpty

        Button(action: onTap) {
            HStack(spacing: 8) {
                Circle()
                    .fill(hasOnlineHub ? Color.green : theme.amber)
                    .frame(width: 8, height: 8)

                Text(group.groupName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if let routeKind {
                    Text(copy.endpointKindBadge(routeKind))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.brand)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.brandSoft, in: Capsule())
                }

                Spacer(minLength: 4)

                Text(copy.groupOnlineCount(online: onlineCount, total: totalCount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
