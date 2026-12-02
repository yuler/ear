import Foundation

public struct AppCopy: Sendable {
    public let language: AppLanguage

    public init(_ language: AppLanguage) {
        self.language = language
    }

    private var zh: Bool { language == .zh }

    public var appTitle: String { "Ear" }
    public var recentlyTitle: String { zh ? "最近" : "Recently" }
    public var cancel: String { zh ? "取消" : "Cancel" }
    public var done: String { zh ? "完成" : "Done" }
    public var close: String { zh ? "关闭" : "Close" }
    public var delete: String { zh ? "删除" : "Delete" }
    public var undo: String { zh ? "撤销" : "Undo" }
    public var retry: String { zh ? "重试" : "Retry" }
    public var openSettings: String { zh ? "去设置开启" : "Open Settings" }
    public var selectAll: String { zh ? "全选" : "Select All" }
    public var deselectAll: String { zh ? "取消全选" : "Deselect All" }

    // Home & Library
    public var continueLearning: String { zh ? "继续学习" : "Continue Learning" }
    public var batchSelectLabel: String { zh ? "批量选择" : "Select" }
    public func selectedCountLabel(_ count: Int) -> String {
        zh ? "已选 \(count)" : "\(count) Selected"
    }
    public var batchDeleteAlertTitle: String { zh ? "删除所选视频？" : "Delete Selected Videos?" }
    public func batchDeleteAlertMessage(_ count: Int) -> String {
        zh ? "将从这台 iPhone 删除 \(count) 个视频。学习进度会保留，之后可以重新镜像。"
           : "This removes \(count) videos from this iPhone. Study progress is kept, and you can mirror again anytime."
    }
    public func toastDeletedBatch(_ count: Int) -> String {
        zh ? "已删除 \(count) 个视频" : "Deleted \(count) videos"
    }
    public var resumePlayLabel: String { zh ? "继续播放" : "Resume Playback" }
    public func heroSentenceMeta(current: Int, total: Int, remainingMinutes: Int?) -> String {
        if let mins = remainingMinutes {
            return zh ? "第 \(current) / \(total) 句 · 约剩 \(mins) 分钟"
                      : "Sentence \(current) / \(total) · ~\(mins) min left"
        }
        return zh ? "第 \(current) / \(total) 句" : "Sentence \(current) / \(total)"
    }
    public func heroRemainingOnly(remainingMinutes: Int) -> String {
        zh ? "约剩 \(remainingMinutes) 分钟" : "~\(remainingMinutes) min left"
    }

    public var syncingSectionTitle: String { zh ? "正在同步" : "Syncing" }
    public var librarySectionTitle: String { zh ? "媒体库" : "Library" }
    public var gridViewLabel: String { zh ? "网格" : "Grid" }
    public var listViewLabel: String { zh ? "列表" : "List" }
    public func libraryStorageSubtitle(downloaded: String, available: String?) -> String {
        if let available {
            return zh ? "已下载 \(downloaded) · iPhone 可用 \(available)"
                      : "Downloaded \(downloaded) · \(available) free"
        }
        return zh ? "已下载 \(downloaded)" : "Downloaded \(downloaded)"
    }

    public var pillNew: String { zh ? "新" : "New" }
    public func pillWatched(_ percent: Int) -> String { zh ? "学到 \(percent)%" : "\(percent)%" }
    public var pillCompleted: String { zh ? "已学完" : "Done" }
    public var pillOffline: String { zh ? "电脑离线" : "Mac Offline" }

    public func syncQueuedMeta(_ sizeText: String) -> String {
        zh ? "排队中 · \(sizeText)" : "Queued · \(sizeText)"
    }
    public func syncEtaSeconds(_ seconds: Int) -> String {
        zh ? "约 \(seconds) 秒" : "~\(seconds)s"
    }
    public func syncEtaMinutes(_ minutes: Int) -> String {
        zh ? "约 \(minutes) 分钟" : "~\(minutes)m"
    }

    public func onComputerOnlyFooter(_ count: Int) -> String {
        zh ? "另有 \(count) 个视频仅在电脑上" : "\(count) more on computer only"
    }
    public var viewAction: String { zh ? "查看" : "View" }
    public var onComputerOnlySection: String { zh ? "仅在电脑上" : "On Computer Only" }
    public var remirror: String { zh ? "重新镜像" : "Mirror Again" }

    // Empty states
    public var unpairedTitle: String { zh ? "把 Mac 上的视频带到 iPhone" : "Bring Your Mac Videos to iPhone" }
    public var unpairedSubtitle: String {
        zh ? "配对一次，之后在同一个 Wi-Fi 下自动同步。"
           : "Pair once, then sync automatically whenever you share Wi-Fi."
    }
    public var unpairedSteps: [(title: String, detail: String)] {
        if zh {
            return [
                ("在 Mac 上打开 Ear", "菜单栏或设置里点「配对手机」，屏幕上会出现二维码"),
                ("用这台 iPhone 扫码", "两台设备连同一个 Wi-Fi，不经过任何服务器"),
                ("视频自动同步", "Mac 上下载好的视频会出现在这里，离线也能学"),
            ]
        }
        return [
            ("Open Ear on your Mac", "Click Pair Mobile in the menu bar or Settings to show a QR code"),
            ("Scan with this iPhone", "Both devices share Wi-Fi directly without any server"),
            ("Videos sync automatically", "Downloads on your Mac appear here for offline study"),
        ]
    }
    public var scanToPair: String { zh ? "扫码配对" : "Scan QR to Pair" }
    public var manualPairBtn: String { zh ? "手动输入配对码" : "Enter Pairing Code" }
    public var manualPairFallback: String { zh ? "没有相机？手动输入配对码" : "No camera? Enter pairing code" }

    public func connectedChip(_ name: String) -> String {
        zh ? "已连接 \(name)" : "Connected to \(name)"
    }
    public var offlineChip: String {
        zh ? "已配对电脑当前离线" : "Paired computer is offline"
    }
    public var justNow: String { zh ? "刚刚" : "Just now" }
    public var noVideosYet: String { zh ? "Mac 上还没有视频" : "No videos on your Mac yet" }
    public var noVideosHint: String {
        zh ? "在 Mac 的 Ear 里粘贴 YouTube 链接 ⌘V，下载完成后会自动同步到这里。"
           : "Paste a YouTube link (⌘V) in Ear on your Mac. Finished downloads sync here automatically."
    }
    public var pullOrTapRefresh: String { zh ? "下拉或点此刷新" : "Pull or tap to refresh" }

    // Status notices
    public var bannerOfflinePending: String {
        zh ? "有视频等待同步，请确认电脑在线并在同一 Wi-Fi"
           : "Videos waiting to sync — keep your computer on the same Wi-Fi"
    }
    public var bannerPausedBg: String { zh ? "后台同步已暂停" : "Background sync paused" }

    // Toasts
    public func toastPaired(_ name: String) -> String { zh ? "已配对 \(name)" : "Paired with \(name)" }
    public func toastRemovedByPC(_ name: String) -> String { zh ? "已被 \(name) 移除配对" : "Unpaired by \(name)" }
    public func toastDeleted(_ title: String) -> String { zh ? "已删除「\(title)」" : "Deleted \"\(title)\"" }
    public func toastClearedAll(_ freedText: String) -> String { zh ? "已清除，释放 \(freedText)" : "Cleared, freed \(freedText)" }
    public var toastFilesUnavailable: String { zh ? "无法打开「文件」App" : "Unable to open Files app" }
    public func toastSyncingTap(_ percent: Int) -> String {
        zh ? "正在镜像 \(percent)%，完成后即可播放" : "Syncing \(percent)% — playable when finished"
    }
    public func toastPrioritized(_ title: String) -> String { zh ? "已优先镜像「\(title)」" : "Prioritized \"\(title)\"" }
    public func toastAwayTap(_ source: String) -> String {
        zh ? "在\(source)的电脑上，连上同一 Wi-Fi 后优先镜像"
           : "On \(source) — will prioritize once connected to its Wi-Fi"
    }
    public var toastCopied: String { zh ? "已复制句子" : "Sentence copied" }

    // Pairing
    public var pairTitle: String { zh ? "配对电脑" : "Pair Computer" }
    public var scannerTitle: String { zh ? "扫描电脑端二维码" : "Scan Desktop QR Code" }
    public var scannerHint: String {
        zh ? "在桌面端 Ear「设置 → 手机镜像」中打开二维码"
           : "Open Settings -> Mobile Mirror on Ear Desktop"
    }
    public var cameraDeniedTitle: String { zh ? "需要相机权限才能扫码" : "Camera Access Required" }
    public var cameraDeniedBody: String {
        zh ? "请在系统设置中允许 Ear 使用相机，或直接手动输入电脑 IP 与 4 位配对码。"
           : "Allow camera access in Settings, or enter your computer address and 4-digit code manually."
    }
    public var addressPlaceholder: String { zh ? "电脑地址（例如 192.168.1.42）" : "Computer address (e.g. 192.168.1.42)" }
    public var codePlaceholder: String { zh ? "4 位配对码" : "4-digit code" }
    public var pasteLinkPlaceholder: String { zh ? "或粘贴 ear://pair 链接" : "Or paste ear://pair link" }
    public var connectButton: String { zh ? "连接并配对" : "Connect & Pair" }
    public var pairingBusy: String { zh ? "正在配对…" : "Pairing..." }
    public var pairSuccess: String { zh ? "配对成功" : "Paired" }
    public func pairError(_ error: MirrorAPIError) -> String {
        switch error {
        case .invalidCode(let left):
            if let left { return zh ? "配对码不对（剩余 \(left) 次）" : "Invalid code (\(left) tries left)" }
            return zh ? "配对码不对" : "Invalid pairing code"
        case .codeExpired: return zh ? "配对码已过期，请在电脑端刷新" : "Pairing code expired"
        case .pairLocked: return zh ? "尝试次数过多，请稍后再试" : "Pairing temporarily locked"
        case .timeout: return zh ? "连接超时，请确认手机与电脑在同一 Wi-Fi" : "Timed out — check that both devices share Wi-Fi"
        case .unreachable: return zh ? "无法连接电脑，请检查局域网权限与地址" : "Cannot reach computer — check Local Network & address"
        default: return zh ? "配对失败，请重试" : "Pairing failed, please try again"
        }
    }

    // Settings
    public var settingsTitle: String { zh ? "设置" : "Settings" }
    public var generalSection: String { zh ? "通用" : "General" }
    public var appearanceLabel: String { zh ? "外观" : "Appearance" }
    public var languageLabel: String { zh ? "语言" : "Language" }
    public var syncSection: String { zh ? "同步" : "Sync" }
    public var backgroundSyncLabel: String { zh ? "后台同步" : "Background Sync" }
    public var backgroundSyncFooter: String {
        zh ? "切到后台时继续下载，系统可能会暂停较大的任务。"
           : "Continue downloading in the background; iOS may pause larger transfers."
    }
    public var offlineStorageSection: String { zh ? "离线存储" : "Offline Storage" }
    public func downloadedVideosCount(_ count: Int) -> String {
        zh ? "已下载 \(count) 个视频" : "\(count) Videos Downloaded"
    }
    public func storageAvailableLabel(_ available: String) -> String {
        zh ? "iPhone 可用 \(available)" : "\(available) Available"
    }
    public var storageLocationLabel: String { zh ? "存放位置" : "Location" }
    public var storageLocationPath: String { zh ? "我的 iPhone › Ear" : "On My iPhone › Ear" }
    public var openInFilesLabel: String { zh ? "在「文件」中打开" : "Open in Files" }
    public var clearAllDownloadsLabel: String { zh ? "清除全部下载" : "Clear All Downloads" }
    public var offlineStorageFooter: String {
        zh ? "视频保存在「文件」App 的「我的 iPhone › Ear」里。用数据线连接 Mac 后，也可以在 Finder 侧边栏选中这台 iPhone，在「文件」标签页里找到 Ear。清除后视频会移到「仅在电脑上」，不会自动重新下载。"
           : "Videos are saved in the Files app under On My iPhone › Ear, and are also accessible via Finder when connected by cable. Cleared videos move to On Computer Only and will not re-download automatically."
    }
    public var clearAllAlertTitle: String { zh ? "清除全部下载？" : "Clear All Downloads?" }
    public func clearAllAlertMessage(count: Int, sizeText: String) -> String {
        zh ? "将从这台 iPhone 删除 \(count) 个视频，释放 \(sizeText)。学习进度和电脑配对会保留，之后可以随时重新镜像。"
           : "This removes \(count) videos from this iPhone and frees \(sizeText). Study progress and paired computers are kept, and you can mirror again anytime."
    }
    public var clearAction: String { zh ? "清除" : "Clear" }

    public var pairedMacsSection: String { zh ? "已配对的电脑" : "Paired Computers" }
    public var pairNewMac: String { zh ? "配对新电脑" : "Pair New Computer" }
    public var disconnectMac: String { zh ? "断开" : "Disconnect" }
    public var onlineBadge: String { zh ? "在线" : "Online" }
    public var offlineBadge: String { zh ? "离线" : "Offline" }
    public var pairedMacsFooter: String {
        zh ? "一台 iPhone 可以同时配对多台电脑，视频按电脑分别同步。"
           : "One iPhone can pair with multiple computers; videos sync per computer."
    }
    public func appearanceName(_ a: AppAppearance) -> String {
        switch a {
        case .system: return zh ? "跟随系统" : "System"
        case .light: return zh ? "浅色" : "Light"
        case .dark: return zh ? "深色" : "Dark"
        }
    }

    // Player
    public var blindMask: String { zh ? "盲听遮罩" : "Blind Mask" }
    public var sentencePause: String { zh ? "单句暂停" : "Sentence Pause" }
    public var subtitleBlocker: String { zh ? "遮挡硬字幕" : "Subtitle Blocker" }
    public var maskLabel: String { zh ? "遮罩" : "Mask" }
    public var holdToDrag: String { zh ? "按住拖动" : "Hold to drag" }
    public var resetBlocker: String { zh ? "重置遮挡" : "Reset blocker" }
    public var closeBlocker: String { zh ? "关闭遮挡" : "Close blocker" }
    public var sentenceLength: String { zh ? "分句长度" : "Sentence Length" }
    public func sentenceLengthName(_ m: SentenceLengthMode) -> String {
        switch m {
        case .short: return zh ? "短句" : "Short"
        case .medium: return zh ? "中句" : "Medium"
        case .long: return zh ? "长句" : "Long"
        }
    }
    public var rawSubtitles: String { zh ? "原始字幕" : "Raw Subtitles" }
    public var videoInfo: String { zh ? "视频信息" : "Video Info" }
    public var noCaptions: String { zh ? "此视频暂无离线字幕" : "No offline captions for this video" }
    public var tapToReveal: String { zh ? "点击显示字幕" : "Tap to reveal" }
    public var mediaUnavailable: String { zh ? "无法加载本地媒体文件" : "Local media file is unavailable" }
    public var fullscreen: String { zh ? "全屏播放" : "Fullscreen" }
    public var back: String { zh ? "返回" : "Back" }
    public var play: String { zh ? "播放" : "Play" }
    public var pause: String { zh ? "暂停" : "Pause" }
    public var mute: String { zh ? "静音" : "Mute" }
    public var unmute: String { zh ? "取消静音" : "Unmute" }
    public var repeatSentence: String { zh ? "复读当前句" : "Repeat Sentence" }
    public var revealSentence: String { zh ? "显示字幕" : "Reveal Sentence" }
    public var hideSentence: String { zh ? "隐藏字幕" : "Hide Sentence" }
    public var copy: String { zh ? "复制" : "Copy" }
    public var bookmark: String { zh ? "收藏句子" : "Bookmark" }
    public var unbookmark: String { zh ? "取消收藏" : "Remove Bookmark" }
    public var selectedWord: String { zh ? "已选单词" : "Selected Word" }
    public var starWord: String { zh ? "收藏生词" : "Star Word" }
    public var unstarWord: String { zh ? "取消收藏生词" : "Unstar Word" }
    public var note: String { zh ? "笔记" : "Note" }
    public var editNote: String { zh ? "编辑笔记" : "Edit Note" }
    public var notePlaceholder: String { zh ? "记录这句的生词、连读或理解…" : "Add a note for this sentence..." }
    public var save: String { zh ? "保存" : "Save" }
    public var clearNote: String { zh ? "清除笔记" : "Clear Note" }
    public var collapse: String { zh ? "收起" : "Collapse" }
    public var expand: String { zh ? "展开" : "Expand" }
    public var subtitleTrack: String { zh ? "字幕轨道" : "Subtitle Track" }
    public var autoGenerated: String { zh ? "自动生成" : "Auto" }
    public var resolution: String { zh ? "分辨率" : "Resolution" }
    public var quality: String { zh ? "画质" : "Quality" }
    public var site: String { zh ? "来源" : "Site" }
    public var switchToSideLayout: String { zh ? "切换为左右分栏" : "Switch to Side-by-Side" }
    public var switchToStackedLayout: String { zh ? "切换为上下分栏" : "Switch to Stacked" }
    public var prioritizeSync: String { zh ? "优先镜像" : "Prioritize Sync" }
}
