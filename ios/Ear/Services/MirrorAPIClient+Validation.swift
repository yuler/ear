import Foundation

extension HTTPMirrorAPIClient {
    public static func validatePairJSON(_ obj: [String: Any]) -> PairResponse? {
        guard let serverId = (obj["serverId"] as? String)?.trimmingCharacters(in: .whitespaces),
              !serverId.isEmpty, serverId.count <= 128,
              let deviceId = (obj["deviceId"] as? String)?.trimmingCharacters(in: .whitespaces),
              !deviceId.isEmpty, deviceId.count <= 128,
              let token = (obj["token"] as? String)?.trimmingCharacters(in: .whitespaces),
              token.count >= 16, token.count <= 256 else {
            return nil
        }
        let serverName = (obj["serverName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let shortName = (obj["shortName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let transport: TransportKind = (obj["transport"] as? String) == "relay" ? .relay : .lan
        return PairResponse(
            serverId: serverId,
            serverName: serverName.isEmpty ? serverId : String(serverName.prefix(128)),
            shortName: shortName.isEmpty ? String((serverName.isEmpty ? serverId : serverName).prefix(32)) : String(shortName.prefix(32)),
            deviceId: deviceId,
            token: token,
            transport: transport
        )
    }

    public static func validateCatalogJSON(_ obj: [String: Any]) -> CatalogResponse? {
        guard let rawItems = obj["items"] as? [[String: Any]] else { return nil }
        let serverId = (obj["serverId"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let serverName = (obj["serverName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let shortName = (obj["shortName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let items: [RemoteCatalogItem] = rawItems.compactMap { it in
            guard let videoId = it["videoId"] as? String, MirrorValidation.isSafeVideoId(videoId),
                  let rawExt = (it["mediaExt"] as? String)?.trimmingCharacters(in: .whitespaces).lowercased(),
                  MirrorValidation.isSafeMediaExt(rawExt),
                  let sizeNum = it["sizeBytes"] as? NSNumber else {
                return nil
            }
            let sizeBytes = sizeNum.int64Value
            guard sizeBytes >= 0, sizeBytes <= MirrorConstants.maxRemoteMediaBytes else { return nil }

            let updatedAt = (it["updatedAt"] as? NSNumber)?.int64Value ?? 0
            let createdAt = (it["createdAt"] as? NSNumber).flatMap { $0.int64Value >= 0 ? $0.int64Value : nil }
            let durationMs = (it["durationMs"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil }
            let videoWidth = (it["videoWidth"] as? NSNumber).flatMap { $0.intValue > 0 ? $0.intValue : nil }
            let videoHeight = (it["videoHeight"] as? NSNumber).flatMap { $0.intValue > 0 ? $0.intValue : nil }
            let rawSha = it["contentSha256"] as? String
            let sha = rawSha.flatMap { MirrorValidation.isSha256Hex($0) ? $0.lowercased() : nil }
            let rawTitle = (it["title"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            let title = rawTitle.isEmpty ? videoId : String(rawTitle.prefix(300))
            let rawMime = (it["mimeType"] as? String)?.trimmingCharacters(in: .whitespaces).lowercased() ?? "video/mp4"
            let quality = (it["quality"] as? String)?.trimmingCharacters(in: .whitespaces)
            let rawUrl = (it["url"] as? String)?.trimmingCharacters(in: .whitespaces)
            let url = rawUrl.flatMap { $0.isEmpty ? nil : String($0.prefix(512)) }
            let rawSite = (it["site"] as? String)?.trimmingCharacters(in: .whitespaces)
            let site = rawSite.flatMap { $0.isEmpty ? nil : String($0.prefix(64)) }
            let rawSubLabel = (it["subtitleLabel"] as? String)?.trimmingCharacters(in: .whitespaces)
            let subtitleLabel = rawSubLabel.flatMap { $0.isEmpty ? nil : String($0.prefix(128)) }
            let subtitleIsAuto = it["subtitleIsAuto"] as? Bool
            let rawSecSubLabel = (it["secondarySubtitleLabel"] as? String)?.trimmingCharacters(in: .whitespaces)
            let secondarySubtitleLabel = rawSecSubLabel.flatMap { $0.isEmpty ? nil : String($0.prefix(128)) }
            let secondarySubtitleIsAuto = it["secondarySubtitleIsAuto"] as? Bool
            let rawCapSha = it["captionsSha256"] as? String
            let captionsSha256 = rawCapSha.flatMap { MirrorValidation.isSha256Hex($0) ? $0.lowercased() : nil }
            let rawSecCapSha = it["secondaryCaptionsSha256"] as? String
            let secondaryCaptionsSha256 = rawSecCapSha.flatMap { MirrorValidation.isSha256Hex($0) ? $0.lowercased() : nil }
            return RemoteCatalogItem(
                videoId: videoId,
                title: title,
                thumbnailUrl: MirrorValidation.sanitizeThumbnailUrl(it["thumbnailUrl"] as? String),
                url: url,
                site: site,
                durationMs: durationMs,
                videoWidth: videoWidth,
                videoHeight: videoHeight,
                sizeBytes: sizeBytes,
                contentSha256: sha,
                quality: quality.flatMap { $0.isEmpty ? nil : String($0.prefix(32)) },
                subtitleLabel: subtitleLabel,
                subtitleIsAuto: subtitleIsAuto,
                secondarySubtitleLabel: secondarySubtitleLabel,
                secondarySubtitleIsAuto: secondarySubtitleIsAuto,
                mediaExt: rawExt,
                mimeType: rawMime.contains("/") ? rawMime : "video/mp4",
                hasCaptions: (it["hasCaptions"] as? Bool) == true,
                hasSecondaryCaptions: (it["hasSecondaryCaptions"] as? Bool) == true,
                captionsSha256: captionsSha256,
                secondaryCaptionsSha256: secondaryCaptionsSha256,
                hasPoster: (it["hasPoster"] as? Bool) == true,
                createdAt: createdAt,
                updatedAt: max(0, updatedAt)
            )
        }
        let rawUpdates = (obj["captionUpdates"] as? [[String: Any]]) ?? []
        let captionUpdates: [RemoteCaptionUpdate] = rawUpdates.compactMap { it in
            guard let videoId = it["videoId"] as? String, MirrorValidation.isSafeVideoId(videoId) else {
                return nil
            }
            let rawSubLabel = (it["subtitleLabel"] as? String)?.trimmingCharacters(in: .whitespaces)
            let subtitleLabel = rawSubLabel.flatMap { $0.isEmpty ? nil : String($0.prefix(128)) }
            let subtitleIsAuto = it["subtitleIsAuto"] as? Bool
            let rawSecSubLabel = (it["secondarySubtitleLabel"] as? String)?.trimmingCharacters(in: .whitespaces)
            let secondarySubtitleLabel = rawSecSubLabel.flatMap { $0.isEmpty ? nil : String($0.prefix(128)) }
            let secondarySubtitleIsAuto = it["secondarySubtitleIsAuto"] as? Bool
            let rawCapSha = it["captionsSha256"] as? String
            let captionsSha256 = rawCapSha.flatMap { MirrorValidation.isSha256Hex($0) ? $0.lowercased() : nil }
            let rawSecCapSha = it["secondaryCaptionsSha256"] as? String
            let secondaryCaptionsSha256 = rawSecCapSha.flatMap { MirrorValidation.isSha256Hex($0) ? $0.lowercased() : nil }
            let updatedAt = (it["updatedAt"] as? NSNumber)?.int64Value ?? 0
            return RemoteCaptionUpdate(
                videoId: videoId,
                subtitleLabel: subtitleLabel,
                subtitleIsAuto: subtitleIsAuto,
                secondarySubtitleLabel: secondarySubtitleLabel,
                secondarySubtitleIsAuto: secondarySubtitleIsAuto,
                hasCaptions: (it["hasCaptions"] as? Bool) == true,
                hasSecondaryCaptions: (it["hasSecondaryCaptions"] as? Bool) == true,
                captionsSha256: captionsSha256,
                secondaryCaptionsSha256: secondaryCaptionsSha256,
                updatedAt: max(0, updatedAt)
            )
        }
        return CatalogResponse(
            serverId: serverId,
            serverName: serverName,
            shortName: shortName,
            items: items,
            captionUpdates: captionUpdates
        )
    }

    public static func validateGroupLibraryJSON(_ obj: [String: Any]) -> GroupLibraryResponse? {
        guard let catalog = validateCatalogJSON(obj) else { return nil }
        let groupId = (obj["groupId"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let deviceId = (obj["deviceId"] as? String)?.trimmingCharacters(in: .whitespaces) ?? catalog.serverId
        let deviceName = (obj["deviceName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? catalog.serverName
        return GroupLibraryResponse(
            groupId: groupId,
            deviceId: deviceId,
            deviceName: deviceName,
            items: catalog.items,
            captionUpdates: catalog.captionUpdates
        )
    }
}
