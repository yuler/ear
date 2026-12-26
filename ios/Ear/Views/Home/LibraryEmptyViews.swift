import SwiftUI

struct UnpairedEmptyView: View {
    let theme: EarTheme
    let copy: AppCopy
    let onScanPair: () -> Void
    let onManualPair: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                linkIllustration
                    .padding(.top, 14)
                    .padding(.bottom, 22)

                Text(copy.unpairedTitle)
                    .font(.title3.weight(.bold))
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 6)

                Text(copy.unpairedSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 18)

                VStack(spacing: 0) {
                    let steps = copy.unpairedSteps
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(theme.brand, in: Circle())
                                .padding(.top, 1)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(step.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if index < steps.count - 1 {
                            Divider()
                                .padding(.leading, 52)
                        }
                    }
                }
                .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.bottom, 20)

                Button(action: onScanPair) {
                    Label(copy.scanToPair, systemImage: "qrcode.viewfinder")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.brand)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Button(copy.manualPairFallback, action: onManualPair)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.brand)
                    .padding(.top, 14)
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .background(theme.groupedGround)
    }

    private var linkIllustration: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(theme.brandSoft)
                .frame(width: 68, height: 68)
                .overlay {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(theme.brand)
                }

            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                ZStack {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 1))
                        path.addLine(to: CGPoint(x: 92, y: 1))
                    }
                    .stroke(theme.line, style: StrokeStyle(lineWidth: 2, dash: [5, 5]))
                    .frame(width: 92, height: 2)

                    Image(systemName: "wifi")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.secondary)
                        .offset(y: -22)

                    ForEach(0..<3, id: \.self) { idx in
                        let phase = ((t / 2.4) + Double(idx) / 3.0).truncatingRemainder(dividingBy: 1.0)
                        let opacity: Double = {
                            if phase < 0.15 { return phase / 0.15 }
                            if phase > 0.85 { return (1.0 - phase) / 0.15 }
                            return 1.0
                        }()
                        Circle()
                            .fill(theme.brand)
                            .frame(width: 8, height: 8)
                            .opacity(opacity)
                            .offset(x: -42 + CGFloat(phase) * 84)
                    }
                }
                .frame(width: 92, height: 48)
            }

            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(theme.brandSoft)
                .frame(width: 68, height: 68)
                .overlay {
                    Image(systemName: "iphone")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(theme.brand)
                }
        }
    }
}

struct NoVideosEmptyView: View {
    let engine: MirrorEngine
    let theme: EarTheme
    let copy: AppCopy
    let onRefresh: () -> Void
    let onOpenSettings: () -> Void

    @State private var breathe = false

    private var onlineMac: PairedMac? {
        engine.macs.first { engine.onlineMacIds.contains($0.id) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let group = engine.group {
                    GroupStatusStripView(
                        engine: engine,
                        group: group,
                        theme: theme,
                        copy: copy,
                        onTap: onOpenSettings
                    )
                } else {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(onlineMac != nil ? Color.green : theme.dim)
                            .frame(width: 8, height: 8)

                        Text(onlineMac.map { copy.connectedChip($0.name) } ?? copy.offlineChip)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer(minLength: 8)

                        Text(copy.justNow)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(copy.librarySectionTitle)
                        .font(.title2.weight(.bold))
                    Text("0")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.horizontal, 4)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 18) {
                    ForEach(0..<4, id: \.self) { idx in
                        VStack(alignment: .leading, spacing: 6) {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(theme.card)
                                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(theme.dim, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                                )

                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(theme.line)
                                .frame(height: 9)
                                .padding(.trailing, 14)

                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(theme.line)
                                .frame(width: 72, height: 9)
                        }
                        .opacity(breathe ? 0.45 : 0.9)
                        .animation(
                            .easeInOut(duration: 1.6)
                                .repeatForever(autoreverses: true)
                                .delay(Double(idx) * 0.15),
                            value: breathe
                        )
                    }
                }

                VStack(spacing: 10) {
                    Text(copy.noVideosYet)
                        .font(.headline)
                    Text(copy.noVideosHint)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(copy.pullOrTapRefresh, action: onRefresh)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.brand)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(theme.brandSoft, in: Capsule())
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }
            .frame(maxWidth: 720)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .background(theme.groupedGround)
        .onAppear { breathe = true }
    }
}
