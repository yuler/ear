import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct GroupInviteSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var engine: MirrorEngine
    let group: GroupIdentity
    let theme: EarTheme
    let copy: AppCopy

    @State private var session: GroupPeerInviteSession?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 6) {
                        Text(group.groupName)
                            .font(.title3.weight(.semibold))
                        Text(copy.groupInviteSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)

                    if let session {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            inviteCard(session: session, now: context.date)
                        }
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "wifi.exclamationmark")
                                .font(.system(size: 36))
                                .foregroundStyle(theme.amber)
                            Text(copy.groupInviteUnavailable)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .padding(.horizontal, 20)
                        .background(theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    Button {
                        refreshInvite()
                    } label: {
                        Label(copy.groupInviteRefresh, systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding(20)
            }
            .background(theme.groupedGround.ignoresSafeArea())
            .navigationTitle(copy.groupInviteTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.done) { dismiss() }
                }
            }
            .onAppear {
                session = engine.openGroupInvite()
            }
            .task {
                for _ in 0..<10 where session == nil {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                    session = engine.openGroupInvite()
                }
            }
            .onDisappear {
                engine.closeGroupInvite()
            }
        }
    }

    @ViewBuilder
    private func inviteCard(session: GroupPeerInviteSession, now: Date) -> some View {
        let expiresDate = Self.expirationDate(from: session.expiresAt)
        let remainingSec = max(0, Int(expiresDate.timeIntervalSince(now).rounded(.down)))
        let isExpired = remainingSec <= 0

        VStack(spacing: 18) {
            if let qrImage = Self.generateQRCode(from: session.joinURL) {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 220, height: 220)
                    .padding(14)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .opacity(isExpired || session.isLocked ? 0.35 : 1)
            }

            VStack(spacing: 6) {
                Text(copy.groupInviteCodeLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text(formattedCode(session.code))
                    .font(.system(size: 34, weight: .bold, design: .monospaced))
                    .tracking(6)
                    .foregroundStyle(isExpired || session.isLocked ? .secondary : .primary)
            }

            if session.isLocked {
                Text(copy.groupInviteLocked)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            } else if isExpired {
                Text(copy.groupInviteExpired)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(theme.amber)
            } else {
                Text(copy.groupInviteExpiresIn(Self.formatCountdown(remainingSec)))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if let ep = engine.peerServer?.currentEndpoint {
                Text(ep.routeKey)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospaced()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func refreshInvite() {
        engine.closeGroupInvite()
        session = engine.openGroupInvite()
    }

    private func formattedCode(_ code: String) -> String {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "----" : trimmed
    }

    private static func expirationDate(from raw: Int64) -> Date {
        let seconds = raw > 10_000_000_000 ? Double(raw) / 1000.0 : Double(raw)
        return Date(timeIntervalSince1970: seconds)
    }

    private static func formatCountdown(_ totalSeconds: Int) -> String {
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }

    private static func generateQRCode(from string: String) -> UIImage? {
        guard let data = string.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
