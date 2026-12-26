import Foundation

struct PersistedAppState: Codable {
    var settings: MirrorSettings = MirrorSettings()
    var macs: [PairedMac] = []
    var catalogs: [String: [RemoteCatalogItem]] = [:]
    var removedItems: [String: LocalItemRecord] = [:]
    var studyProgress: [String: StudyProgressSummary] = [:]
    var group: GroupIdentity? = nil

    init(
        settings: MirrorSettings = MirrorSettings(),
        macs: [PairedMac] = [],
        catalogs: [String: [RemoteCatalogItem]] = [:],
        removedItems: [String: LocalItemRecord] = [:],
        studyProgress: [String: StudyProgressSummary] = [:],
        group: GroupIdentity? = nil
    ) {
        self.settings = settings
        self.macs = macs
        self.catalogs = catalogs
        self.removedItems = removedItems
        self.studyProgress = studyProgress
        self.group = group
    }

    private enum CodingKeys: String, CodingKey {
        case settings
        case macs
        case catalogs
        case removedItems
        case studyProgress
        case group
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.settings = try c.decodeIfPresent(MirrorSettings.self, forKey: .settings) ?? MirrorSettings()
        self.macs = try c.decodeIfPresent([PairedMac].self, forKey: .macs) ?? []
        // Lenient: a single bad catalog item must not wipe paired Macs / settings / progress.
        self.catalogs = Self.decodeCatalogsLeniently(from: c)
        self.removedItems = try c.decodeIfPresent([String: LocalItemRecord].self, forKey: .removedItems) ?? [:]
        self.studyProgress = try c.decodeIfPresent([String: StudyProgressSummary].self, forKey: .studyProgress) ?? [:]
        self.group = try c.decodeIfPresent(GroupIdentity.self, forKey: .group)
    }

    private struct FailableCatalogItem: Decodable {
        let value: RemoteCatalogItem?
        init(from decoder: Decoder) throws {
            let single = try decoder.singleValueContainer()
            self.value = try? single.decode(RemoteCatalogItem.self)
        }
    }

    private static func decodeCatalogsLeniently(
        from container: KeyedDecodingContainer<CodingKeys>
    ) -> [String: [RemoteCatalogItem]] {
        let raw: [String: [FailableCatalogItem]]
        do {
            raw = try container.decodeIfPresent(
                [String: [FailableCatalogItem]].self,
                forKey: .catalogs
            ) ?? [:]
        } catch {
            return [:]
        }
        var result: [String: [RemoteCatalogItem]] = [:]
        for (macId, items) in raw {
            let kept = items.compactMap(\.value)
            if !kept.isEmpty {
                result[macId] = kept
            }
        }
        return result
    }
}

extension DiskMirrorFileStore {
    public nonisolated func loadStateSync() -> PersistedMobileData? {
        let stateFileURL = rootURL.appendingPathComponent("state.json")
        let libraryDirURL = rootURL.appendingPathComponent("library", isDirectory: true)
        let appState: PersistedAppState
        if let data = try? Data(contentsOf: stateFileURL),
           let decoded = try? JSONDecoder().decode(PersistedAppState.self, from: data) {
            appState = decoded
        } else {
            appState = PersistedAppState()
        }

        var localItems = appState.removedItems
        if let entries = try? FileManager.default.contentsOfDirectory(at: libraryDirURL, includingPropertiesForKeys: nil) {
            let decoder = JSONDecoder()
            for url in entries where url.pathExtension == "json" {
                let stem = url.deletingPathExtension().lastPathComponent
                guard MirrorValidation.isSafeVideoId(stem),
                      let raw = try? Data(contentsOf: url),
                      let record = try? decoder.decode(LocalItemRecord.self, from: raw),
                      record.videoId == stem else {
                    continue
                }
                localItems[record.videoId] = record
            }
        }

        return PersistedMobileData(
            settings: appState.settings,
            macs: appState.macs,
            localItems: localItems,
            catalogs: appState.catalogs,
            studyProgress: appState.studyProgress,
            group: appState.group
        )
    }

    public func loadState() async -> PersistedMobileData {
        loadStateSync() ?? PersistedMobileData()
    }

    public func saveState(_ data: PersistedMobileData) async {
        Self.ensureInternalDirectory(rootURL)
        try? fm.createDirectory(at: libraryRootURL, withIntermediateDirectories: true)

        var removedItems: [String: LocalItemRecord] = [:]
        let encoder = JSONEncoder()
        for (videoId, record) in data.localItems {
            if record.state == .removed {
                removedItems[videoId] = record
                if let metaURL = try? videoMetadataURL(videoId: videoId), fm.fileExists(atPath: metaURL.path) {
                    try? fm.removeItem(at: metaURL)
                }
            } else if let metaURL = try? videoMetadataURL(videoId: videoId),
                      let encoded = try? encoder.encode(record) {
                try? encoded.write(to: metaURL, options: .atomic)
            }
        }

        let appState = PersistedAppState(
            settings: data.settings,
            macs: data.macs,
            catalogs: data.catalogs,
            removedItems: removedItems,
            studyProgress: data.studyProgress,
            group: data.group
        )
        guard let encoded = try? encoder.encode(appState) else { return }
        try? encoded.write(to: stateURL, options: .atomic)
    }

    public func saveLocalItem(_ record: LocalItemRecord) async {
        Self.ensureInternalDirectory(rootURL)
        guard let metaURL = try? videoMetadataURL(videoId: record.videoId) else { return }
        if record.state == .removed {
            try? fm.removeItem(at: metaURL)
            return
        }
        try? fm.createDirectory(at: libraryRootURL, withIntermediateDirectories: true)
        guard let encoded = try? JSONEncoder().encode(record) else { return }
        try? encoded.write(to: metaURL, options: .atomic)
    }
}
