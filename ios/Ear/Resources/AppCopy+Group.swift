import Foundation

extension AppCopy {
    public var groupSection: String { t("group_section") }
    public var groupJoinTitle: String { t("group_join_title") }
    public var groupJoinButton: String { t("group_join_button") }
    public var groupJoinNew: String { t("group_join_new") }
    public var groupJoiningBusy: String { t("group_joining_busy") }
    public var groupJoinedSuccess: String { t("group_joined_success") }
    public var groupPasteLinkPlaceholder: String { t("group_paste_link_placeholder") }
    public var groupIdLabel: String { t("group_id_label") }
    public var groupThisDevice: String { t("group_this_device") }
    public var groupRevokeAction: String { t("group_revoke_action") }
    public var groupRevokeAlertTitle: String { t("group_revoke_alert_title") }
    public func groupRevokeAlertMessage(_ name: String) -> String { f("group_revoke_alert_message", name) }
    public var groupLeaveAction: String { t("group_leave_action") }
    public var groupLeaveAlertTitle: String { t("group_leave_alert_title") }
    public func groupLeaveAlertMessage(_ name: String) -> String { f("group_leave_alert_message", name) }
    public var groupCustomEndpointPlaceholder: String { t("group_custom_endpoint_placeholder") }
    public var groupAddEndpoint: String { t("group_add_endpoint") }
    public var groupCustomEndpointInvalid: String { t("group_custom_endpoint_invalid") }
    public var groupMembersFooter: String { t("group_members_footer") }

    public func groupOnlineCount(online: Int, total: Int) -> String {
        f("group_online_count", online, total)
    }

    public func groupRoleBadge(_ role: DeviceRole) -> String {
        switch role {
        case .hub: return t("group_role_hub")
        case .mobile: return t("group_role_mobile")
        }
    }

    public func endpointKindBadge(_ kind: EndpointKind) -> String {
        switch kind {
        case .bonjour: return t("group_endpoint_bonjour")
        case .lan: return t("group_endpoint_lan")
        case .tailscale: return t("group_endpoint_tailscale")
        case .manual: return t("group_endpoint_manual")
        }
    }

    public func toastJoinedGroup(_ name: String) -> String { f("toast_joined_group", name) }
    public func toastRevokedFromGroup(_ name: String) -> String { f("toast_revoked_from_group", name) }
    public func toastDeviceRevoked(_ name: String) -> String { f("toast_device_revoked", name) }
    public func toastDeletedFromGroup(_ title: String) -> String { f("toast_deleted_from_group", title) }

    public var removeDownload: String { t("remove_download") }
    public var deleteFromGroup: String { t("delete_from_group") }
    public var deleteFromGroupAlertTitle: String { t("delete_from_group_alert_title") }
    public func deleteFromGroupAlertMessage(_ title: String) -> String { f("delete_from_group_alert_message", title) }

    public func handoffPlayingOn(_ deviceName: String) -> String { f("handoff_playing_on", deviceName) }
    public func handoffPausedOn(_ deviceName: String) -> String { f("handoff_paused_on", deviceName) }
    public var handoffContinue: String { t("handoff_continue") }
    public var handoffStreamBadge: String { t("handoff_stream_badge") }
    public func syncedFromNotice(deviceName: String, timeText: String) -> String {
        f("synced_from_notice", deviceName, timeText)
    }
    public func handoffStreamingNotice(deviceName: String) -> String {
        f("handoff_streaming_notice", deviceName)
    }

    // MARK: - M3 Group Invite & Mobile Peer Library

    public var groupInviteAction: String { t("group_invite_action") }
    public var groupInviteTitle: String { t("group_invite_title") }
    public var groupInviteSubtitle: String { t("group_invite_subtitle") }
    public var groupInviteCodeLabel: String { t("group_invite_code_label") }
    public func groupInviteExpiresIn(_ countdown: String) -> String { f("group_invite_expires_in", countdown) }
    public var groupInviteExpired: String { t("group_invite_expired") }
    public var groupInviteRefresh: String { t("group_invite_refresh") }
    public var groupInviteUnavailable: String { t("group_invite_unavailable") }
    public var groupInviteLocked: String { t("group_invite_locked") }

    public func peerLibraryTitle(_ peerName: String) -> String { f("peer_library_title", peerName) }
    public var peerLibraryEmpty: String { t("peer_library_empty") }
    public func peerLibraryOpenBanner(_ peerName: String) -> String { f("peer_library_open_banner", peerName) }
    public var peerLibraryOnThisDevice: String { t("peer_library_on_this_device") }
    public var peerLibraryDownloading: String { t("peer_library_downloading") }
    public func peerLibraryWaiting(_ peerName: String) -> String { f("peer_library_waiting", peerName) }
    public var peerLibraryPullAction: String { t("peer_library_pull_action") }
    public func peerLibrarySnapshotCount(_ count: Int) -> String { f("peer_library_snapshot_count", count) }
    public var peerLibraryBrowseHint: String { t("peer_library_browse_hint") }

    // MARK: - M4 Real-Time Remote Playback Control

    public var remoteControlTitle: String { t("remote_control_title") }
    public var remoteControlAction: String { t("remote_control_action") }
    public var remoteStatusConnected: String { t("remote_status_connected") }
    public var remoteStatusReconnecting: String { t("remote_status_reconnecting") }
    public var remoteDevicesSection: String { t("remote_devices_section") }
    public var remoteNoDevices: String { t("remote_no_devices") }
    public func remoteIdleOnDevice(_ deviceName: String) -> String { f("remote_idle_on_device", deviceName) }
    public var remotePlayingBadge: String { t("remote_playing_badge") }
    public var remotePausedBadge: String { t("remote_paused_badge") }
    public var remoteABLoop: String { t("remote_ab_loop") }
    public func remotePushToDevice(_ deviceName: String) -> String { f("remote_push_to_device", deviceName) }
    public func remotePushedToast(_ deviceName: String) -> String { f("remote_pushed_toast", deviceName) }
    public var remotePrevSentence: String { t("remote_prev_sentence") }
    public var remoteNextSentence: String { t("remote_next_sentence") }
    public var remotePlayPause: String { t("remote_play_pause") }
}
