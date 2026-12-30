import SwiftUI

private struct PeerLibraryEntry: Identifiable, Equatable {
    let videoId: String
    let title: String
    let durationMs: Int?
    let hasCaptions: Bool
    let updatedAt: Int64

    var id: String { videoId }
}

struct PeerDeviceLibraryView: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var engine: MirrorEngine
    let peerId: String
    let theme: EarTheme
    let copy: AppCopy
    let onToast: (String) -> Void

    @State private var showOfflineBanner = false

    private var peer: GroupMember? {
        engine.mobilePeers.first(where: { $0.id == peerId })
    }

    private var peerName: String {
        peer?.name ?? "Peer"
    }

    private var isOnline: Bool {
        engine.isMobilePeerOnline(peerId)
    }

    private var hasPendingForPeer: Bool {
        !engine.pendingPulls(forPeerId: peerId).isEmpty
    }

    private var entries: [PeerLibraryEntry] {
        var byId: [String: PeerLibraryEntry] = [:]
        if let inventory = peer?.inventory {
            for item in inventory {
                byId[item.videoId] = PeerLibraryEntry(
                    videoId: item.videoId,
                    title: item.title,
                    durationMs: item.durationMs,
                    hasCaptions: item.hasCaptions,
                    updatedAt: item.updatedAt
                )
            }
        }
        if let catalog = engine.peerCatalogs[peerId] {
            for item in catalog {
                byId[item.videoId] = PeerLibraryEntry(
                    videoId: item.videoId,
                    title: item.title,
                    durationMs: item.durationMs,
                    hasCaptions: item.hasCaptions,
                    updatedAt: item.updatedAt
                )
            }
        }
        return byId.values.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.videoId < rhs.videoId
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(isOnline ? Color.green : Color.secondary.opacity(0.4))
                            .frame(width: 9, height: 9)
                        Text(peerName)
                            .font(.headline)
                        Spacer(minLength: 8)
                        Text(isOnline ? copy.onlineBadge : copy.offlineBadge)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isOnline ? theme.ready : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(isOnline ? theme.readySoft : theme.well, in: Capsule())
                    }

                    if !isOnline && (showOfflineBanner || hasPendingForPeer) {
                        HStack(spacing: 10) {
                            Image(systemName: "iphone.radiowaves.left.and.right")
                                .foregroundStyle(theme.amber)
                            Text(copy.peerLibraryOpenBanner(peerName))
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.primary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    if entries.isEmpty {
                        Text(copy.peerLibraryEmpty)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(entries) { entry in
                            entryRow(entry)
                        }
                    }
                }
            }
            .navigationTitle(copy.peerLibraryTitle(peerName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.done) { dismiss() }
                }
            }
            .task {
                if isOnline {
                    await engine.refreshPeerLibrary(peerId: peerId)
                }
            }
        }
    }

    private func entryRow(_ entry: PeerLibraryEntry) -> some View {
        let localRec = engine.localItems[entry.videoId]
        let isReady = localRec?.state == .ready
        let isDownloading = engine.activeVideoIds.contains(entry.videoId)
        let isWaiting = engine.hasPendingPull(videoId: entry.videoId, peerId: peerId)

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title.isEmpty ? entry.videoId : entry.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)

                HStack(spacing: 6) {
                    if let durationMs = entry.durationMs, durationMs > 0 {
                        Text(Self.formatDuration(ms: durationMs))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    if entry.hasCaptions {
                        Text("CC")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.brand)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(theme.brandSoft, in: Capsule())
                    }
                }
            }

            Spacer(minLength: 8)

            if isReady {
                Label(copy.peerLibraryOnThisDevice, systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.ready)
            } else if isDownloading {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text(downloadingLabel(for: localRec))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.brand)
                        .monospacedDigit()
                }
            } else if isWaiting {
                Text(copy.peerLibraryWaiting(peerName))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.amber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(theme.amber.opacity(0.14), in: Capsule())
            } else {
                Button(copy.peerLibraryPullAction) {
                    Task {
                        let outcome = await engine.pullVideoFromMobilePeer(
                            videoId: entry.videoId,
                            peerId: peerId
                        )
                        switch outcome {
                        case .waitingForPeerOnline(let name):
                            showOfflineBanner = true
                            onToast(copy.peerLibraryOpenBanner(name))
                        case .started, .alreadyReady, .unavailable:
                            break
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    private func downloadingLabel(for record: LocalItemRecord?) -> String {
        guard let record, record.sizeBytes > 0 else {
            return copy.peerLibraryDownloading
        }
        let pct = min(99, max(0, Int((Double(record.downloadedBytes) / Double(record.sizeBytes)) * 100)))
        return "\(copy.peerLibraryDownloading) \(pct)%"
    }

    private static func formatDuration(ms: Int) -> String {
        let totalSec = max(0, ms / 1000)
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
