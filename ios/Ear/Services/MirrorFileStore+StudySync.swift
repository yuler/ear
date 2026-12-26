import Foundation

public extension MirrorFileStoring {
    func loadSyncedStudyState(videoId: String) async -> SyncedStudyState? { nil }
    func saveSyncedStudyState(_ state: SyncedStudyState) async {}
    func loadAllSyncedStudyStates() async -> [SyncedStudyState] { [] }
    func loadStudySyncMetadata() async -> StudySyncMetadata { StudySyncMetadata() }
    func saveStudySyncMetadata(_ meta: StudySyncMetadata) async {}
}

extension DiskMirrorFileStore {
    private var studySyncMetaURL: URL {
        rootURL.appendingPathComponent("study-sync-meta.json")
    }

    public func loadSyncedStudyState(videoId: String) async -> SyncedStudyState? {
        guard let dir = try? videoDir(videoId: videoId),
              let data = try? Data(contentsOf: dir.appendingPathComponent("study-crdt.json")),
              let decoded = try? JSONDecoder().decode(SyncedStudyState.self, from: data) else {
            return nil
        }
        return decoded
    }

    public func saveSyncedStudyState(_ state: SyncedStudyState) async {
        guard let dir = try? videoDir(videoId: state.videoId) else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let encoded = try? JSONEncoder().encode(state) else { return }
        try? encoded.write(to: dir.appendingPathComponent("study-crdt.json"), options: .atomic)
    }

    public func loadAllSyncedStudyStates() async -> [SyncedStudyState] {
        guard let entries = try? fm.contentsOfDirectory(
            at: libraryRootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let decoder = JSONDecoder()
        var results: [SyncedStudyState] = []
        for entry in entries {
            let videoId = entry.lastPathComponent
            guard MirrorValidation.isSafeVideoId(videoId) else { continue }
            let crdtURL = entry.appendingPathComponent("study-crdt.json")
            guard let data = try? Data(contentsOf: crdtURL),
                  let decoded = try? decoder.decode(SyncedStudyState.self, from: data) else {
                continue
            }
            results.append(decoded)
        }
        return results
    }

    public func loadStudySyncMetadata() async -> StudySyncMetadata {
        guard let data = try? Data(contentsOf: studySyncMetaURL),
              let decoded = try? JSONDecoder().decode(StudySyncMetadata.self, from: data) else {
            return StudySyncMetadata()
        }
        return decoded
    }

    public func saveStudySyncMetadata(_ meta: StudySyncMetadata) async {
        Self.ensureInternalDirectory(rootURL)
        guard let encoded = try? JSONEncoder().encode(meta) else { return }
        try? encoded.write(to: studySyncMetaURL, options: .atomic)
    }
}
