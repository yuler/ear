import Foundation

/// Typed UI copy facade over `Localizable.xcstrings` via `LanguageManager`.
/// Views keep calling `AppCopy(language)`; strings live in the String Catalog.
public struct AppCopy: Sendable {
    public let language: AppLanguage

    public init(_ language: AppLanguage) {
        self.language = language
    }

    private func t(_ key: String) -> String {
        LanguageManager.string(key, language: language)
    }

    private func f(_ key: String, _ arguments: CVarArg...) -> String {
        let template = t(key)
        return String(format: template, locale: language.locale, arguments: arguments)
    }

    public var appTitle: String { t("app_title") }
    public var recentlyTitle: String { t("recently_title") }
    public var cancel: String { t("cancel") }
    public var done: String { t("done") }
    public var close: String { t("close") }
    public var delete: String { t("delete") }
    public var undo: String { t("undo") }
    public var retry: String { t("retry") }
    public var openSettings: String { t("open_settings") }
    public var selectAll: String { t("select_all") }
    public var deselectAll: String { t("deselect_all") }

    public var continueLearning: String { t("continue_learning") }
    public var batchSelectLabel: String { t("batch_select") }
    public func selectedCountLabel(_ count: Int) -> String { f("selected_count", count) }
    public var batchDeleteAlertTitle: String { t("batch_delete_alert_title") }
    public func batchDeleteAlertMessage(_ count: Int) -> String { f("batch_delete_alert_message", count) }
    public func toastDeletedBatch(_ count: Int) -> String { f("toast_deleted_batch", count) }
    public var resumePlayLabel: String { t("resume_play") }

    public func heroSentenceMeta(current: Int, total: Int, remainingMinutes: Int?) -> String {
        if let mins = remainingMinutes {
            return f("hero_sentence_meta_remaining", current, total, mins)
        }
        return f("hero_sentence_meta", current, total)
    }

    public func heroRemainingOnly(remainingMinutes: Int) -> String {
        f("hero_remaining_only", remainingMinutes)
    }

    public var syncingSectionTitle: String { t("syncing_section") }
    public var librarySectionTitle: String { t("library_section") }
    public var searchLibraryPrompt: String { t("search_library_prompt") }
    public var gridViewLabel: String { t("grid_view") }
    public var listViewLabel: String { t("list_view") }

    public func libraryStorageSubtitle(downloaded: String, available: String?) -> String {
        if let available {
            return f("library_storage_with_available", downloaded, available)
        }
        return f("library_storage", downloaded)
    }

    public var pillNew: String { t("pill_new") }
    public func pillWatched(_ percent: Int) -> String { f("pill_watched", percent) }
    public var pillCompleted: String { t("pill_completed") }
    public var pillOffline: String { t("pill_offline") }

    public func syncQueuedMeta(_ sizeText: String) -> String { f("sync_queued_meta", sizeText) }
    public func syncEtaSeconds(_ seconds: Int) -> String { f("sync_eta_seconds", seconds) }
    public func syncEtaMinutes(_ minutes: Int) -> String { f("sync_eta_minutes", minutes) }

    public func onComputerOnlyFooter(_ count: Int) -> String { f("on_computer_only_footer", count) }
    public var viewAction: String { t("view_action") }
    public var onComputerOnlySection: String { t("on_computer_only_section") }
    public var remirror: String { t("remirror") }

    public var unpairedTitle: String { t("unpaired_title") }
    public var unpairedSubtitle: String { t("unpaired_subtitle") }
    public var unpairedSteps: [(title: String, detail: String)] {
        [
            (t("unpaired_step_1_title"), t("unpaired_step_1_detail")),
            (t("unpaired_step_2_title"), t("unpaired_step_2_detail")),
            (t("unpaired_step_3_title"), t("unpaired_step_3_detail")),
        ]
    }

    public var scanToPair: String { t("scan_to_pair") }
    public var manualPairBtn: String { t("manual_pair_btn") }
    public var manualPairFallback: String { t("manual_pair_fallback") }

    public func connectedChip(_ name: String) -> String { f("connected_chip", name) }
    public var offlineChip: String { t("offline_chip") }
    public var justNow: String { t("just_now") }
    public var noVideosYet: String { t("no_videos_yet") }
    public var noVideosHint: String { t("no_videos_hint") }
    public var pullOrTapRefresh: String { t("pull_or_tap_refresh") }

    public var bannerOfflinePending: String { t("banner_offline_pending") }
    public var bannerPausedBg: String { t("banner_paused_bg") }

    public func toastPaired(_ name: String) -> String { f("toast_paired", name) }
    public func toastRemovedByPC(_ name: String) -> String { f("toast_removed_by_pc", name) }
    public func toastDeleted(_ title: String) -> String { f("toast_deleted", title) }
    public func toastClearedAll(_ freedText: String) -> String { f("toast_cleared_all", freedText) }
    public var toastFilesUnavailable: String { t("toast_files_unavailable") }
    public func toastSyncingTap(_ percent: Int) -> String { f("toast_syncing_tap", percent) }
    public func toastPrioritized(_ title: String) -> String { f("toast_prioritized", title) }
    public func toastAwayTap(_ source: String) -> String { f("toast_away_tap", source) }
    public var toastCopied: String { t("toast_copied") }

    public var pairTitle: String { t("pair_title") }
    public var scannerTitle: String { t("scanner_title") }
    public var scannerHint: String { t("scanner_hint") }
    public var cameraDeniedTitle: String { t("camera_denied_title") }
    public var cameraDeniedBody: String { t("camera_denied_body") }
    public var addressPlaceholder: String { t("address_placeholder") }
    public var codePlaceholder: String { t("code_placeholder") }
    public var pasteLinkPlaceholder: String { t("paste_link_placeholder") }
    public var connectButton: String { t("connect_button") }
    public var pairingBusy: String { t("pairing_busy") }
    public var pairSuccess: String { t("pair_success") }

    public func pairError(_ error: MirrorAPIError) -> String {
        switch error {
        case .invalidCode(let left):
            if let left { return f("pair_error_invalid_code_left", left) }
            return t("pair_error_invalid_code")
        case .codeExpired: return t("pair_error_code_expired")
        case .pairLocked: return t("pair_error_pair_locked")
        case .timeout: return t("pair_error_timeout")
        case .unreachable: return t("pair_error_unreachable")
        default: return t("pair_error_generic")
        }
    }

    public var settingsTitle: String { t("settings_title") }
    public var generalSection: String { t("general_section") }
    public var appearanceLabel: String { t("appearance_label") }
    public var languageLabel: String { t("language_label") }
    public var syncSection: String { t("sync_section") }
    public var backgroundSyncLabel: String { t("background_sync_label") }
    public var backgroundSyncFooter: String { t("background_sync_footer") }
    public var offlineStorageSection: String { t("offline_storage_section") }
    public func downloadedVideosCount(_ count: Int) -> String { f("downloaded_videos_count", count) }
    public func storageAvailableLabel(_ available: String) -> String { f("storage_available_label", available) }
    public var storageLocationLabel: String { t("storage_location_label") }
    public var storageLocationPath: String { t("storage_location_path") }
    public var openInFilesLabel: String { t("open_in_files") }
    public var clearAllDownloadsLabel: String { t("clear_all_downloads") }
    public var offlineStorageFooter: String { t("offline_storage_footer") }
    public var clearAllAlertTitle: String { t("clear_all_alert_title") }
    public func clearAllAlertMessage(count: Int, sizeText: String) -> String {
        f("clear_all_alert_message", count, sizeText)
    }
    public var clearAction: String { t("clear_action") }

    public var pairedMacsSection: String { t("paired_macs_section") }
    public var pairNewMac: String { t("pair_new_mac") }
    public var disconnectMac: String { t("disconnect_mac") }
    public var onlineBadge: String { t("online_badge") }
    public var offlineBadge: String { t("offline_badge") }
    public var pairedMacsFooter: String { t("paired_macs_footer") }

    public func appearanceName(_ a: AppAppearance) -> String {
        switch a {
        case .system: return t("appearance_system")
        case .light: return t("appearance_light")
        case .dark: return t("appearance_dark")
        }
    }

    public var blindMask: String { t("blind_mask") }
    public var sentencePause: String { t("sentence_pause") }
    public var subtitleBlocker: String { t("subtitle_blocker") }
    public var showSubtitles: String { t("show_subtitles") }
    public var hideSubtitles: String { t("hide_subtitles") }
    public var transcript: String { t("transcript") }
    public var showTranscript: String { t("show_transcript") }
    public var hideTranscript: String { t("hide_transcript") }
    public var maskLabel: String { t("mask_label") }
    public var holdToDrag: String { t("hold_to_drag") }
    public var resetBlocker: String { t("reset_blocker") }
    public var closeBlocker: String { t("close_blocker") }
    public var decreaseCaptionSize: String { t("decrease_caption_size") }
    public var increaseCaptionSize: String { t("increase_caption_size") }
    public var resetCaption: String { t("reset_caption") }
    public var captionPlaceholder: String { t("caption_placeholder") }

    public var rawSubtitles: String { t("raw_subtitles") }
    public var videoInfo: String { t("video_info") }
    public var noCaptions: String { t("no_captions") }
    public var upNextTitle: String { t("up_next") }
    public var upNextEmpty: String { t("up_next_empty") }
    public var tapToReveal: String { t("tap_to_reveal") }
    public var mediaUnavailable: String { t("media_unavailable") }
    public var fullscreen: String { t("fullscreen") }
    public var exitFullscreen: String { t("exit_fullscreen") }
    public var speedBoost2x: String { t("speed_boost_2x") }
    public var resizeVideoHandle: String { t("resize_video_handle") }
    public var pictureInPicture: String { t("pictureInPicture") }
    public var back: String { t("back") }
    public var play: String { t("play") }
    public var pause: String { t("pause") }
    public var replay: String { t("replay") }
    public var mute: String { t("mute") }
    public var unmute: String { t("unmute") }
    public var repeatSentence: String { t("repeat_sentence") }
    public var previousSentence: String { t("previous_sentence") }
    public var nextSentence: String { t("next_sentence") }
    public var revealSentence: String { t("reveal_sentence") }
    public var hideSentence: String { t("hide_sentence") }
    public var copy: String { t("copy") }
    public var bookmark: String { t("bookmark") }
    public var unbookmark: String { t("unbookmark") }
    public var selectedWord: String { t("selected_word") }
    public var starWord: String { t("star_word") }
    public var unstarWord: String { t("unstar_word") }
    public var note: String { t("note") }
    public var editNote: String { t("edit_note") }
    public var notePlaceholder: String { t("note_placeholder") }
    public var save: String { t("save") }
    public var clearNote: String { t("clear_note") }
    public var collapse: String { t("collapse") }
    public var expand: String { t("expand") }
    public var subtitleTrack: String { t("subtitle_track") }
    public var autoGenerated: String { t("auto_generated") }
    public var resolution: String { t("resolution") }
    public var quality: String { t("quality") }
    public var site: String { t("site") }
    public var switchToSideLayout: String { t("switch_to_side_layout") }
    public var switchToStackedLayout: String { t("switch_to_stacked_layout") }
    public var prioritizeSync: String { t("prioritize_sync") }

    public var audioBadge: String { t("audio_badge") }
    public var infoTitle: String { t("info_title") }
    public var infoVideoId: String { t("info_video_id") }
    public var infoFormat: String { t("info_format") }
    public var infoSize: String { t("info_size") }
    public var infoDuration: String { t("info_duration") }
    public var infoSha256: String { t("info_sha256") }
    public var infoLocalFile: String { t("info_local_file") }
    public var airplay: String { t("airplay") }
    public func airplayingTo(_ device: String) -> String { f("airplaying_to", device) }
    public func castingTo(_ device: String) -> String { f("casting_to", device) }
    public var stopCasting: String { t("stop_casting") }
    public var castTitle: String { t("cast_title") }
    public var castDLNASection: String { t("cast_dlna_section") }
    public var castDLNAFooter: String { t("cast_dlna_footer") }
    public var castNoDLNADevices: String { t("cast_no_dlna_devices") }
    public var castLocalNetworkDeniedTitle: String { t("cast_local_network_denied_title") }
    public var castLocalNetworkDeniedBody: String { t("cast_local_network_denied_body") }
    public var castRescan: String { t("cast_rescan") }
    public var castManualIPPlaceholder: String { t("cast_manual_ip_placeholder") }
    public var castAddAndConnect: String { t("cast_add_and_connect") }
    public var castAirPlayRowTitle: String { t("cast_airplay_row_title") }
    public var castAirPlayRowSubtitle: String { t("cast_airplay_row_subtitle") }
    public var bilingualMode: String { t("bilingual_mode") }
    public var primaryOnlyMode: String { t("primary_only_mode") }
    public var toggleBilingual: String { t("toggle_bilingual") }

    public func wpmLabel(_ wpm: Int) -> String { f("wpm_label", wpm) }
    public func sentenceIndexWpm(index: Int, total: Int, wpm: Int) -> String {
        f("sentence_index_wpm", index, total, wpm)
    }
}
