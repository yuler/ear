import Foundation
import Observation
import UIKit

// Transfer scheduling: MirrorEngine+Transfer.swift. Storage: MirrorEngine+Storage.swift. Group v2: MirrorEngine+Group.swift.

public enum MirrorNotice: Equatable, Sendable {
    case removedByPC(macName: String)
    case revokedFromGroup(groupName: String)
}

enum TransferAuth: Sendable {
    case group(GroupAuthContext)
    case legacy(String)
}

@MainActor
@Observable
public final class MirrorEngine {
    public private(set) var settings: MirrorSettings = MirrorSettings()
    public internal(set) var macs: [PairedMac] = []
    public internal(set) var onlineMacIds: Set<String> = []
    public internal(set) var catalogs: [String: [RemoteCatalogItem]] = [:]
    public internal(set) var localItems: [String: LocalItemRecord] = [:]
    public private(set) var studyProgress: [String: StudyProgressSummary] = [:]
    public internal(set) var group: GroupIdentity?
    public internal(set) var activeEndpointByMacId: [String: DeviceEndpoint] = [:]
    public internal(set) var activeVideoIds: Set<String> = []
    public internal(set) var priorityQueue: [String] = []
    public private(set) var pausedInBackground: Bool = false
    public internal(set) var lastNotice: MirrorNotice?
    public private(set) var isHydrated: Bool = false
    public internal(set) var availableDeviceBytes: Int64?
    public internal(set) var transferBytesPerSecond: Double = 0

    let api: MirrorAPIClientProtocol
    let files: MirrorFileStoring
    let tokens: TokenStoring
    public let endpointRouter: EndpointRouter
    let enableBonjour: Bool
    var bonjourBrowser: GroupBonjourBrowser?
    var bonjourDiscoveredDeviceIds: Set<String> = []
    let posterFrameExtractor: @Sendable (URL) async -> Data?
    var activeTasks: [String: Task<Void, Never>] = [:]
    var activeTransferMacs: [String: String] = [:]
    var posterTasks: [String: Task<Void, Never>] = [:]
    var finishedPosterAttempts: Set<String> = []
    var pendingDeleteFileRefs: [String: (localFileName: String?, captionsFileName: String?, secondaryCaptionsFileName: String?, thumbnailFileName: String?)] = [:]
    private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid
    private var isPolling = false
    @ObservationIgnored private var thumbnailURLCache: [String: URL] = [:]

    public init(
        api: MirrorAPIClientProtocol = HTTPMirrorAPIClient(),
        files: MirrorFileStoring = DiskMirrorFileStore(),
        tokens: TokenStoring = KeychainTokenStore(),
        enableBonjour: Bool = true,
        posterFrameExtractor: @escaping @Sendable (URL) async -> Data? = {
            await PosterFrameExtractor.extractJPEG(from: $0)
        }
    ) {
        self.api = api
        self.files = files
        self.tokens = tokens
        self.enableBonjour = enableBonjour
        if let httpClient = api as? HTTPMirrorAPIClient {
            self.endpointRouter = httpClient.router
        } else {
            self.endpointRouter = EndpointRouter()
        }
        self.posterFrameExtractor = posterFrameExtractor
        if let initial = files.loadStateSync() {
            self.settings = initial.settings
            self.macs = initial.macs
            self.catalogs = initial.catalogs
            self.localItems = initial.localItems
            self.studyProgress = initial.studyProgress
            self.group = initial.group
        }
    }

    public var documentsDirectoryURL: URL {
        files.documentsDirectoryURL
    }

    public var filesAppURL: URL? {
        let path = files.documentsDirectoryURL.path
        var allowed = CharacterSet.urlPathAllowed
        allowed.insert(charactersIn: "/")
        let encoded = path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path
        return URL(string: "shareddocuments://\(encoded)")
    }

    public var library: [MirrorItemView] {
        MirrorSelectors.buildLibraryView(
            macs: macs,
            onlineMacIds: onlineMacIds,
            pausedInBackground: pausedInBackground,
            catalogs: catalogs,
            localItems: localItems,
            activeVideoIds: activeVideoIds,
            priorityQueue: priorityQueue
        )
    }

    public var syncStats: SyncStats {
        MirrorSelectors.computeSyncStats(library)
    }

    public var storageSummary: OfflineStorageSummary {
        MirrorSelectors.computeOfflineStorageSummary(localItems)
    }

    public var continueLearningCandidate: (item: MirrorItemView, progress: StudyProgressSummary)? {
        let readyItems = library.filter { $0.status == .ready }
        var best: (item: MirrorItemView, progress: StudyProgressSummary)?
        for item in readyItems {
            guard let summary = studyProgress[item.videoId],
                  summary.hasStarted,
                  !summary.isCompleted else { continue }
            if let currentBest = best {
                if (summary.lastOpenedAt ?? 0) > (currentBest.progress.lastOpenedAt ?? 0) {
                    best = (item, summary)
                }
            } else {
                best = (item, summary)
            }
        }
        return best
    }

    public func progress(for videoId: String) -> StudyProgressSummary? {
        studyProgress[videoId]
    }

    public func hydrate() async {
        guard !isHydrated else { return }
        let data = await files.loadState()
        settings = data.settings
        macs = data.macs
        catalogs = data.catalogs
        studyProgress = data.studyProgress
        group = data.group

        let migrated = await files.migrateLegacyFilesIfNeeded(localItems: data.localItems)
        localItems = migrated
        await backfillStudyProgressIfNeeded()
        await files.cleanupOrphanedPublicFiles(forRemovedItems: localItems)
        await reconcileExternalDeletions()
        await refreshAvailableDeviceBytes()
        if let group {
            endpointRouter.setManualEndpoints(group.manualEndpoints)
            startGroupBonjourIfNeeded()
        }
        isHydrated = true
        persist()
        Task { [weak self] in
            await self?.backfillMissingPostersIfNeeded()
        }
    }

    func backfillMissingPostersIfNeeded() async {
        let readyItems = localItems.values.filter { $0.state == .ready }
        for rec in readyItems {
            if let thumb = rec.thumbnailFileName,
               await files.thumbnailURL(videoId: rec.videoId, fileName: thumb) != nil {
                continue
            }
            guard let localName = rec.localFileName,
                  let mediaURL = await files.mediaURL(videoId: rec.videoId, fileName: localName) else {
                continue
            }
            guard let jpeg = await posterFrameExtractor(mediaURL),
                  let savedPath = try? await files.writeThumbnail(videoId: rec.videoId, title: rec.title, data: jpeg) else {
                continue
            }
            guard var current = localItems[rec.videoId], current.state == .ready else { continue }
            current.thumbnailFileName = savedPath
            localItems[rec.videoId] = current
            await files.saveLocalItem(current)
            persist()
        }
    }

    func backfillStudyProgressIfNeeded() async {
        for (videoId, rec) in localItems where rec.state == .ready && studyProgress[videoId] == nil {
            let state = await files.loadStudyState(videoId: videoId)
            let durationSec: Double? = {
                if let ms = rec.durationMs, ms > 0 { return Double(ms) / 1000.0 }
                return nil
            }()
            let summary = StudyProgressSummary(
                lastOpenedAt: state.lastOpenedAt,
                lastPositionSec: state.lastPositionSec,
                durationSec: durationSec,
                lastSentenceIndex: state.lastSentenceIndex,
                totalSentences: state.totalSentences
            )
            if summary.hasStarted {
                studyProgress[videoId] = summary
            }
        }
    }

    public func persist() {
        let snapshot = PersistedMobileData(
            settings: settings,
            macs: macs,
            localItems: localItems,
            catalogs: catalogs,
            studyProgress: studyProgress,
            group: group
        )
        Task { await files.saveState(snapshot) }
    }

    public func clearNotice() {
        lastNotice = nil
    }

    public func updateAppearance(_ appearance: AppAppearance) {
        settings.appearance = appearance
        persist()
    }

    public func updateLanguage(_ language: AppLanguage) {
        settings.language = language
        persist()
    }

    public func updateBackgroundSync(_ enabled: Bool) {
        settings.backgroundSync = enabled
        persist()
    }

    public func updateLibraryViewMode(_ mode: LibraryViewMode) {
        guard settings.libraryViewMode != mode else { return }
        settings.libraryViewMode = mode
        persist()
    }

    public func updateShowSubtitles(_ show: Bool) {
        guard settings.showSubtitles != show else { return }
        settings.showSubtitles = show
        persist()
    }

    public func updateShowVideoCaptions(_ show: Bool) {
        guard settings.showVideoCaptions != show else { return }
        settings.showVideoCaptions = show
        persist()
    }

    public func updateShowBilingualSubtitles(_ show: Bool) {
        guard settings.showBilingualSubtitles != show else { return }
        settings.showBilingualSubtitles = show
        persist()
    }

    public func macSyncCounts(for macId: String) -> (done: Int, total: Int) {
        MirrorSelectors.computeMacSyncCounts(macId: macId, catalogs: catalogs, localItems: localItems)
    }

    public func playableURL(for item: MirrorItemView) async -> URL? {
        guard let fileName = item.localFileName else { return nil }
        return await files.mediaURL(videoId: item.videoId, fileName: fileName)
    }

    public func cachedThumbnailURL(for videoId: String) -> URL? {
        thumbnailURLCache[videoId]
    }

    public func thumbnailURL(for item: MirrorItemView) async -> URL? {
        guard let fileName = item.thumbnailFileName else { return nil }
        let resolved = await files.thumbnailURL(videoId: item.videoId, fileName: fileName)
        if let resolved {
            thumbnailURLCache[item.videoId] = resolved
        }
        return resolved
    }

    public func loadCaptions(for videoId: String) async -> LoadedLocalCaptions {
        let fileName = localItems[videoId]?.captionsFileName
        guard let data = await files.readCaptions(videoId: videoId, fileName: fileName) else {
            return LoadedLocalCaptions()
        }
        let primary = CaptionPlayback.parseCaptionsPayload(data)
        let secFileName = localItems[videoId]?.secondaryCaptionsFileName
        guard let secData = await files.readSecondaryCaptions(videoId: videoId, fileName: secFileName) else {
            return primary
        }
        let secondary = CaptionPlayback.parseCaptionsPayload(secData)
        guard !secondary.cues.isEmpty else { return primary }
        let aligned = CaptionPlayback.alignSecondaryCues(secondary.cues, to: primary.sentences)
        return LoadedLocalCaptions(
            videoId: primary.videoId,
            title: primary.title,
            track: primary.track,
            secondaryTrack: secondary.track,
            cues: primary.cues,
            secondaryCues: secondary.cues,
            sentences: aligned
        )
    }

    public func loadStudyState(for videoId: String) async -> VideoStudyState {
        await files.loadStudyState(videoId: videoId)
    }

    public func saveStudyState(_ state: VideoStudyState, for videoId: String, durationSec: Double? = nil) {
        let effectiveDuration: Double? = {
            if let durationSec, durationSec > 0 { return durationSec }
            if let ms = localItems[videoId]?.durationMs, ms > 0 { return Double(ms) / 1000.0 }
            return studyProgress[videoId]?.durationSec
        }()
        let summary = StudyProgressSummary(
            lastOpenedAt: state.lastOpenedAt ?? studyProgress[videoId]?.lastOpenedAt,
            lastPositionSec: state.lastPositionSec,
            durationSec: effectiveDuration,
            lastSentenceIndex: state.lastSentenceIndex,
            totalSentences: state.totalSentences
        )
        studyProgress[videoId] = summary
        persist()
        Task { await files.saveStudyState(videoId: videoId, state: state) }
    }

    @discardableResult
    public func pairWith(
        host: String,
        port: Int,
        code: String,
        deviceName: String = UIDevice.current.name
    ) async throws -> PairedMac {
        let existingDeviceId = macs.first?.deviceId
        let response = try await api.pair(
            host: host,
            port: port,
            code: code,
            deviceName: deviceName,
            deviceId: existingDeviceId
        )
        tokens.save(token: response.token, forServerId: response.serverId)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let paired = PairedMac(
            id: response.serverId,
            name: response.serverName,
            shortName: response.shortName,
            transport: response.transport,
            host: host,
            port: port,
            deviceId: response.deviceId,
            pairedAt: nowMs,
            lastSyncedAt: nil
        )
        if let idx = macs.firstIndex(where: { $0.id == paired.id }) {
            macs[idx] = paired
        } else {
            macs.append(paired)
        }
        onlineMacIds.insert(paired.id)
        persist()
        await pollMac(paired)
        return paired
    }

    public func unpairMac(id: String) async {
        guard let mac = macs.first(where: { $0.id == id }) else { return }
        if let token = tokens.token(forServerId: id) {
            await api.unpair(mac: mac, token: token)
        }
        removeMacLocally(id: id, notifyRemovedByPC: false)
    }

    func removeMacLocally(id: String, notifyRemovedByPC: Bool) {
        let removedName = macs.first(where: { $0.id == id })?.shortName
        let posterVideoIds = catalogs[id]?.map(\.videoId) ?? []
        tokens.removeToken(forServerId: id)
        macs.removeAll { $0.id == id }
        onlineMacIds.remove(id)
        catalogs.removeValue(forKey: id)

        for videoId in posterVideoIds {
            cancelPosterAttempt(videoId: videoId)
        }
        for (videoId, taskMacId) in activeTransferMacs where taskMacId == id {
            activeTasks[videoId]?.cancel()
            activeTasks.removeValue(forKey: videoId)
            activeTransferMacs.removeValue(forKey: videoId)
            activeVideoIds.remove(videoId)
        }
        if activeVideoIds.isEmpty { transferBytesPerSecond = 0 }

        // Discard partial files that no remaining paired Mac provides.
        let remainingIds = Set(catalogs.values.flatMap { $0.map(\.videoId) })
        for (vid, rec) in localItems where rec.state == .partial && !remainingIds.contains(vid) {
            localItems.removeValue(forKey: vid)
            Task {
                await files.removeVideoFiles(
                    videoId: vid,
                    localFileName: rec.localFileName,
                    captionsFileName: rec.captionsFileName,
                    secondaryCaptionsFileName: rec.secondaryCaptionsFileName,
                    thumbnailFileName: rec.thumbnailFileName,
                    preserveStudyState: true
                )
            }
        }

        if notifyRemovedByPC, let name = removedName {
            lastNotice = .removedByPC(macName: name)
        }
        persist()
        scheduleTransfers()
    }

    public func pollAllMacs() async {
        guard !isPolling, !macs.isEmpty else { return }
        if pausedInBackground { return }
        isPolling = true
        defer { isPolling = false }

        let currentMacs = macs
        for mac in currentMacs {
            await pollMac(mac)
        }
        scheduleTransfers()
    }

    private func pollMac(_ mac: PairedMac) async {
        if let group, let secret = tokens.loadGroupSecret(forGroupId: group.groupId) {
            await pollGroupHub(mac, group: group, secret: secret)
            return
        }
        guard let token = tokens.token(forServerId: mac.id) else {
            onlineMacIds.remove(mac.id)
            return
        }
        do {
            let catalog = try await api.fetchLibrary(mac: mac, token: token)
            onlineMacIds.insert(mac.id)
            catalogs[mac.id] = catalog.items
            if let idx = macs.firstIndex(where: { $0.id == mac.id }) {
                macs[idx].lastSyncedAt = Int64(Date().timeIntervalSince1970 * 1000)
                if !catalog.serverName.isEmpty { macs[idx].name = catalog.serverName }
                if !catalog.shortName.isEmpty { macs[idx].shortName = catalog.shortName }
            }
            let counts = macSyncCounts(for: mac.id)
            await syncUpdatedCaptionsIfNeeded(for: mac, token: token, catalog: catalog)
            await api.reportStatus(
                mac: mac,
                token: token,
                syncedCount: counts.done,
                totalCount: counts.total,
                background: pausedInBackground,
                items: buildDeviceInventory()
            )
            persist()
        } catch MirrorAPIError.unpaired {
            removeMacLocally(id: mac.id, notifyRemovedByPC: true)
        } catch {
            onlineMacIds.remove(mac.id)
        }
    }

    public func prioritize(videoId: String) {
        priorityQueue.removeAll { $0 == videoId }
        priorityQueue.insert(videoId, at: 0)
        // If all slots are busy with non-priority transfers, preempt one normal transfer.
        if activeVideoIds.count >= MirrorConstants.maxConcurrentTransfers,
           !activeVideoIds.contains(videoId),
           let victim = activeVideoIds.first(where: { !priorityQueue.contains($0) }) {
            activeTasks[victim]?.cancel()
            activeTasks.removeValue(forKey: victim)
            activeTransferMacs.removeValue(forKey: victim)
            activeVideoIds.remove(victim)
        }
        scheduleTransfers()
    }

    public func setAppLifecycle(isBackground: Bool) {
        if isBackground {
            if !settings.backgroundSync {
                pausedInBackground = true
                cancelAllTransfers()
            } else if !activeVideoIds.isEmpty {
                beginBackgroundGraceTask()
            }
        } else {
            pausedInBackground = false
            endBackgroundGraceTask()
            Task {
                await reconcileExternalDeletions()
                await refreshAvailableDeviceBytes()
                await pollAllMacs()
            }
        }
    }

    private func beginBackgroundGraceTask() {
        guard backgroundTaskId == .invalid else { return }
        backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "EarLANMirror") { [weak self] in
            Task { @MainActor in
                self?.pausedInBackground = true
                self?.cancelAllTransfers()
                self?.endBackgroundGraceTask()
            }
        }
    }

    func endBackgroundGraceTask() {
        guard backgroundTaskId != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskId)
        backgroundTaskId = .invalid
    }

    func cancelAllTransfers() {
        for task in activeTasks.values { task.cancel() }
        activeTasks.removeAll()
        activeTransferMacs.removeAll()
        activeVideoIds.removeAll()
        transferBytesPerSecond = 0
        for videoId in posterTasks.keys {
            cancelPosterAttempt(videoId: videoId)
        }
    }
}
