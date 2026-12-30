import CryptoKit
import Foundation

extension MirrorEngine {
    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func buildDeviceInventory() -> [DeviceInventoryItem] {
        localItems.values
            .filter { $0.state == .ready }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { rec in
                DeviceInventoryItem(
                    videoId: rec.videoId,
                    title: rec.title,
                    thumbnailUrl: rec.thumbnailUrl,
                    url: rec.url,
                    durationMs: rec.durationMs,
                    hasCaptions: rec.captionsFileName != nil || rec.hasCaptions,
                    hasSecondaryCaptions: rec.secondaryCaptionsFileName != nil || rec.hasSecondaryCaptions == true,
                    subtitleLabel: rec.subtitleLabel,
                    subtitleIsAuto: rec.subtitleIsAuto,
                    secondarySubtitleLabel: rec.secondarySubtitleLabel,
                    secondarySubtitleIsAuto: rec.secondarySubtitleIsAuto,
                    captionsSha256: rec.captionsSha256,
                    secondaryCaptionsSha256: rec.secondaryCaptionsSha256,
                    updatedAt: rec.updatedAt
                )
            }
    }

    /// Pull primary/secondary captions from Mac for already-downloaded `.ready` videos
    /// when Mac has captions that iOS is missing or whose content digest changed.
    func syncUpdatedCaptionsIfNeeded(
        for mac: PairedMac,
        token: String,
        catalog: CatalogResponse
    ) async {
        await syncUpdatedCaptionsIfNeeded(for: mac, auth: .legacy(token), catalog: catalog)
    }

    func syncUpdatedCaptionsIfNeeded(
        for mac: PairedMac,
        auth: TransferAuth,
        catalog: CatalogResponse
    ) async {
        struct RemoteCaptionMeta {
            let hasCaptions: Bool
            let hasSecondaryCaptions: Bool
            let captionsSha256: String?
            let secondaryCaptionsSha256: String?
            let subtitleLabel: String?
            let subtitleIsAuto: Bool?
            let secondarySubtitleLabel: String?
            let secondarySubtitleIsAuto: Bool?
            let updatedAt: Int64
        }

        var sources: [String: RemoteCaptionMeta] = [:]
        for item in catalog.items {
            sources[item.videoId] = RemoteCaptionMeta(
                hasCaptions: item.hasCaptions,
                hasSecondaryCaptions: item.hasSecondaryCaptions,
                captionsSha256: item.captionsSha256,
                secondaryCaptionsSha256: item.secondaryCaptionsSha256,
                subtitleLabel: item.subtitleLabel,
                subtitleIsAuto: item.subtitleIsAuto,
                secondarySubtitleLabel: item.secondarySubtitleLabel,
                secondarySubtitleIsAuto: item.secondarySubtitleIsAuto,
                updatedAt: item.updatedAt
            )
        }
        for upd in catalog.captionUpdates {
            if let existing = sources[upd.videoId], existing.updatedAt >= upd.updatedAt {
                continue
            }
            sources[upd.videoId] = RemoteCaptionMeta(
                hasCaptions: upd.hasCaptions,
                hasSecondaryCaptions: upd.hasSecondaryCaptions,
                captionsSha256: upd.captionsSha256,
                secondaryCaptionsSha256: upd.secondaryCaptionsSha256,
                subtitleLabel: upd.subtitleLabel,
                subtitleIsAuto: upd.subtitleIsAuto,
                secondarySubtitleLabel: upd.secondarySubtitleLabel,
                secondarySubtitleIsAuto: upd.secondarySubtitleIsAuto,
                updatedAt: upd.updatedAt
            )
        }

        var changedAny = false
        let readyIds = localItems.values.filter { $0.state == .ready }.map(\.videoId)
        for videoId in readyIds {
            guard let remote = sources[videoId],
                  var local = localItems[videoId],
                  local.state == .ready else {
                continue
            }

            let needPrimary: Bool = {
                guard remote.hasCaptions else { return false }
                if local.captionsFileName == nil { return true }
                if let remoteSha = remote.captionsSha256, local.captionsSha256 != remoteSha {
                    return true
                }
                return false
            }()

            let needSecondary: Bool = {
                guard remote.hasSecondaryCaptions else { return false }
                if local.secondaryCaptionsFileName == nil { return true }
                if let remoteSha = remote.secondaryCaptionsSha256, local.secondaryCaptionsSha256 != remoteSha {
                    return true
                }
                return false
            }()

            guard needPrimary || needSecondary else { continue }

            var updated = false
            if needPrimary {
                let capData: Data?
                switch auth {
                case .group(let groupAuth):
                    capData = try? await api.fetchGroupCaptions(mac: mac, auth: groupAuth, videoId: videoId)
                case .legacy(let token):
                    capData = try? await api.fetchCaptions(mac: mac, token: token, videoId: videoId)
                }
                if let capData,
                   let savedName = try? await files.writeCaptions(videoId: videoId, title: local.title, data: capData) {
                    local.captionsFileName = savedName
                    local.hasCaptions = true
                    local.captionsSha256 = remote.captionsSha256 ?? Self.sha256Hex(capData)
                    if let label = remote.subtitleLabel { local.subtitleLabel = label }
                    if let isAuto = remote.subtitleIsAuto { local.subtitleIsAuto = isAuto }
                    updated = true
                }
            }

            if needSecondary {
                let secData: Data?
                switch auth {
                case .group(let groupAuth):
                    secData = try? await api.fetchGroupSecondaryCaptions(mac: mac, auth: groupAuth, videoId: videoId)
                case .legacy(let token):
                    secData = try? await api.fetchSecondaryCaptions(mac: mac, token: token, videoId: videoId)
                }
                if let secData,
                   let savedSecName = try? await files.writeSecondaryCaptions(videoId: videoId, title: local.title, data: secData) {
                    local.secondaryCaptionsFileName = savedSecName
                    local.hasSecondaryCaptions = true
                    local.secondaryCaptionsSha256 = remote.secondaryCaptionsSha256 ?? Self.sha256Hex(secData)
                    if let label = remote.secondarySubtitleLabel { local.secondarySubtitleLabel = label }
                    if let isAuto = remote.secondarySubtitleIsAuto { local.secondarySubtitleIsAuto = isAuto }
                    updated = true
                }
            }

            if updated {
                local.updatedAt = max(local.updatedAt, remote.updatedAt)
                localItems[videoId] = local
                await files.saveLocalItem(local)
                changedAny = true
            }
        }

        if changedAny {
            persist()
        }
    }
}
