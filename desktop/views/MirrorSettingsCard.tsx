// QR canvas, endpoint row, and member row helpers live in `./MirrorSettingsParts.tsx`.
import { Clipboard, effect, signal, Text, View } from "nsh";
import { Button, Input, Switch } from "nsh/base";
import {
  mirrorError,
  mirrorRunning,
  mirrorSnapshot,
  mirrorStarting,
  refreshMirrorCode,
  removeMirrorDevice,
  resetMirrorGroupKey,
  setMirrorManualEndpoint,
  startMirrorServer,
  stopMirrorServer,
  type DeviceEndpoint,
} from "../mirror/service";
import { Icon } from "../ui/Icon";
import { settings, updateSettings } from "../ui/settings";
import {
  DeviceRow,
  EndpointRow,
  formatCountdown,
  QrCodeCanvas,
} from "./MirrorSettingsParts";

/** Desktop Settings section for Ear Group & LAN Sync (identity, endpoints, pairing, members). */
export function MirrorSettingsCard() {
  const nowSec = signal(Math.floor(Date.now() / 1000));
  const copied = signal(false);
  const manualDraft = signal(mirrorSnapshot()?.manualEndpoint ?? "");
  const confirmResetKey = signal(false);
  let lastSyncedManual: string | undefined;

  const isZh = () => settings().language === "zh";

  effect(() => {
    if (!mirrorRunning()) return;
    const timer = setInterval(() => {
      nowSec.set(Math.floor(Date.now() / 1000));
    }, 1000);
    return () => clearInterval(timer);
  });

  effect(() => {
    const serverManual = mirrorSnapshot()?.manualEndpoint ?? "";
    if (serverManual !== lastSyncedManual) {
      lastSyncedManual = serverManual;
      manualDraft.set(serverManual);
    }
  });

  const handleToggle = (checked: boolean) => {
    updateSettings({ mirrorEnabled: checked });
    if (checked) startMirrorServer();
    else {
      confirmResetKey.set(false);
      stopMirrorServer();
    }
  };

  const handleCopyPairUrl = async () => {
    const url = mirrorSnapshot()?.pairUrl;
    if (!url) return;
    try {
      await Clipboard.writeText(url);
      copied.set(true);
      setTimeout(() => copied.set(false), 1800);
    } catch {
      // ignore clipboard errors in headless tests
    }
  };

  const handleSaveManual = () => {
    setMirrorManualEndpoint(manualDraft());
  };

  const handleClearManual = () => {
    manualDraft.set("");
    setMirrorManualEndpoint("");
  };

  const handleConfirmResetKey = () => {
    resetMirrorGroupKey();
    confirmResetKey.set(false);
  };

  const snap = () => mirrorSnapshot();
  const resolvedEndpoints = (): DeviceEndpoint[] => {
    const s = snap();
    if (!s) return [];
    if (s.endpoints && s.endpoints.length > 0) return s.endpoints;
    return [{ kind: "lan", scheme: "http", host: s.host, port: s.port }];
  };

  return (
    <View class="flex-col gap-3">
      <View class="flex-row items-center gap-2 px-1">
        <Icon name="link" size={14} tone="primary" />
        <Text class="text-xs font-semibold uppercase tracking-wider text-muted-foreground">
          {isZh() ? "设备群组与同步 (Ear Group)" : "Ear Group & Sync"}
        </Text>
      </View>

      <View class="flex-col rounded-2xl border border-line bg-card p-5 gap-4">
        <View class="flex-row items-center justify-between gap-6">
          <View class="min-w-0 flex-1 gap-0.5">
            <Text class="text-sm font-semibold text-foreground">
              {isZh() ? "群组同步服务 (Hub Server)" : "Group Sync Server (Hub)"}
            </Text>
            <Text class="text-xs leading-relaxed text-muted-foreground">
              {isZh()
                ? "开启后，同一网络（局域网 / Tailscale / 自定义地址）下的设备可扫码加入群组并同步视频与字幕。"
                : "Allow devices on LAN, Tailscale, or a custom URL to join your Group and sync videos and subtitles."}
            </Text>
          </View>
          <Switch
            checked={mirrorRunning() || mirrorStarting()}
            onChange={(e) => handleToggle(e.checked)}
            accessibilityLabel="Enable LAN Mirror Server"
            trackClass="h-5 w-9 rounded-full bg-line p-0.5 checked:bg-primary"
            thumbClass="h-4 w-4 rounded-full bg-background transition checked:translate-x-4"
          />
        </View>

        {mirrorError() ? (
          <Text class="text-xs text-destructive">{mirrorError()}</Text>
        ) : null}

        {mirrorStarting() && !snap() ? (
          <Text class="text-xs text-muted-foreground">
            {isZh() ? "正在启动群组同步服务…" : "Starting Group sync server…"}
          </Text>
        ) : null}

        {mirrorRunning() && snap() ? (
          <View class="flex-col gap-4 border-t border-line pt-4">
            {/* Group identity header */}
            <View class="flex-row flex-wrap items-center justify-between gap-2 rounded-xl border border-line bg-well px-3.5 py-2.5">
              <View class="min-w-0 flex-1 flex-row flex-wrap items-center gap-2">
                <Text class="text-xs font-semibold text-foreground">
                  {snap()!.groupName || snap()!.serverName}
                </Text>
                {snap()!.groupId ? (
                  <Text class="font-mono text-[11px] text-muted-foreground select-text">
                    #{snap()!.groupId!.slice(0, 8)}
                  </Text>
                ) : null}
              </View>
              <View class="flex-row items-center gap-1.5">
                <View class="rounded-full bg-brand-soft px-2 py-0.5">
                  <Text class="text-[10px] font-semibold text-brand">
                    {snap()!.role === "mobile" ? "Mobile" : "Hub"}
                  </Text>
                </View>
                <View class="rounded-full border border-line bg-raised px-2 py-0.5">
                  <Text class="font-mono text-[10px] font-medium text-muted-foreground">
                    {`key v${snap()!.groupKeyVersion ?? 1}`}
                  </Text>
                </View>
              </View>
            </View>

            {snap()!.pairLocked ? (
              <View class="flex-col gap-2.5 rounded-xl border border-destructive/40 bg-danger-soft p-3.5">
                <Text class="text-xs font-semibold text-destructive">
                  {isZh()
                    ? "配对已锁定（连续输错配对码次数过多）"
                    : "Pairing locked (too many failed attempts)"}
                </Text>
                <Text class="text-xs text-muted-foreground">
                  {isZh()
                    ? "为防止暴力尝试，配对已关闭，请点击下方按钮重新开启配对并生成新配对码。"
                    : "Pairing was paused for safety. Re-enable pairing to generate a fresh code."}
                </Text>
                <View class="flex-row items-center gap-2 pt-0.5">
                  <Button
                    onPress={refreshMirrorCode}
                    class="rounded-lg bg-primary px-3 py-1.5 transition active:opacity-80"
                  >
                    <Text class="text-xs font-medium text-primary-foreground">
                      {isZh() ? "重新开启配对" : "Re-enable Pairing"}
                    </Text>
                  </Button>
                </View>
              </View>
            ) : (
              <View class="flex-row items-start gap-5">
                <QrCodeCanvas value={() => snap()?.pairUrl ?? ""} size={148} />

                <View class="min-w-0 flex-1 flex-col gap-2.5">
                  <View class="gap-0.5">
                    <Text class="text-xs text-muted-foreground">
                      {isZh()
                        ? `4 位一次性配对码（${formatCountdown(snap()!.codeExpiresAt, nowSec())} 后刷新）`
                        : `4-digit pairing code (refreshes in ${formatCountdown(snap()!.codeExpiresAt, nowSec())})`}
                    </Text>
                    <Text class="font-mono text-2xl font-bold tracking-[6px] text-foreground select-text">
                      {snap()!.code}
                    </Text>
                  </View>

                  <View class="gap-0.5">
                    <Text class="text-xs text-muted-foreground">
                      {isZh() ? "主地址" : "Primary Address"}
                    </Text>
                    <Text class="font-mono text-xs text-foreground select-text">
                      {snap()!.host}:{snap()!.port} · {snap()!.libraryCount}{" "}
                      {isZh() ? "个可同步视频" : "videos"}
                    </Text>
                  </View>

                  <View class="flex-row flex-wrap items-center gap-2 pt-1">
                    <Button
                      onPress={refreshMirrorCode}
                      class="rounded-lg border border-line bg-raised px-3 py-1.5 transition active:bg-accent"
                    >
                      <Text class="text-xs font-medium text-foreground">
                        {isZh() ? "刷新配对码" : "Refresh Code"}
                      </Text>
                    </Button>
                    <Button
                      onPress={() => void handleCopyPairUrl()}
                      class="rounded-lg border border-line bg-raised px-3 py-1.5 transition active:bg-accent"
                    >
                      <Text class="text-xs font-medium text-foreground">
                        {copied()
                          ? isZh()
                            ? "已复制加入链接"
                            : "Copied Join URL"
                          : isZh()
                            ? "复制加入链接"
                            : "Copy Join URL"}
                      </Text>
                    </Button>
                  </View>
                </View>
              </View>
            )}

            {/* Discovered & custom endpoints */}
            <View class="flex-col gap-2 border-t border-line pt-4">
              <Text class="text-xs font-semibold text-muted-foreground">
                {isZh() ? "可用连接地址" : "Reachable Endpoints"}
              </Text>
              <View class="flex-col gap-1.5">
                {resolvedEndpoints().map((ep) => (
                  <EndpointRow endpoint={ep} isZh={isZh()} />
                ))}
              </View>
              <View class="flex-row items-center gap-2 pt-1">
                <Input
                  value={manualDraft()}
                  onChange={(e) => manualDraft.set(e.value)}
                  onSubmit={handleSaveManual}
                  placeholder={
                    isZh()
                      ? "自定义公网 / 反代地址 (https://ear.example.com)"
                      : "Custom WAN / proxy URL (https://ear.example.com)"
                  }
                  autoCapitalize="none"
                  autoCorrect={false}
                  class="min-w-0 flex-1 rounded-lg border border-line bg-well px-2.5 py-1.5 font-mono text-xs text-foreground placeholder:text-dim"
                />
                <Button
                  onPress={handleSaveManual}
                  class="rounded-lg border border-line bg-raised px-3 py-1.5 transition active:bg-accent"
                >
                  <Text class="text-xs font-medium text-foreground">
                    {isZh() ? "保存" : "Save"}
                  </Text>
                </Button>
                {snap()!.manualEndpoint ? (
                  <Button
                    onPress={handleClearManual}
                    class="rounded-lg border border-line bg-raised px-2.5 py-1.5 transition active:bg-accent"
                  >
                    <Text class="text-xs font-medium text-muted-foreground">
                      {isZh() ? "清除" : "Clear"}
                    </Text>
                  </Button>
                ) : null}
              </View>
            </View>

            {/* Members */}
            <View class="flex-col gap-2 border-t border-line pt-4">
              <View class="flex-row items-center justify-between">
                <Text class="text-xs font-semibold text-muted-foreground">
                  {isZh()
                    ? `群组成员 (${snap()!.devices.length})`
                    : `Group Members (${snap()!.devices.length})`}
                </Text>
                {(snap()!.revokedDeviceIds?.length ?? 0) > 0 ? (
                  <Text class="font-mono text-[11px] text-dim">
                    {isZh()
                      ? `已吊销 ${snap()!.revokedDeviceIds!.length} 台`
                      : `${snap()!.revokedDeviceIds!.length} revoked`}
                  </Text>
                ) : null}
              </View>
              {snap()!.devices.length === 0 ? (
                <Text class="text-xs text-muted-foreground">
                  {isZh()
                    ? "暂无其他群组成员。用 iPhone 扫描上方二维码，或在 Ear iOS 中输入配对码加入。"
                    : "No other members yet. Scan the QR code with Ear on iOS or enter the pairing code."}
                </Text>
              ) : (
                <View class="flex-col gap-2">
                  {snap()!.devices.map((dev) => (
                    <DeviceRow
                      device={dev}
                      isZh={isZh()}
                      onRemove={() => removeMirrorDevice(dev.id)}
                    />
                  ))}
                </View>
              )}
            </View>

            {/* Group security: Reset Group Key */}
            <View class="flex-col gap-2 border-t border-line pt-4">
              {confirmResetKey() ? (
                <View class="flex-col gap-2.5 rounded-xl border border-destructive/40 bg-danger-soft p-3">
                  <Text class="text-xs font-semibold text-destructive">
                    {isZh() ? "确认重置群组密钥？" : "Reset Group Key?"}
                  </Text>
                  <Text class="text-xs text-muted-foreground">
                    {isZh()
                      ? "重置后将生成新密钥并使所有现有设备失效，所有手机都需要重新扫码配对。"
                      : "Resetting rotates the group key and invalidates all paired devices. Every device will need to re-pair."}
                  </Text>
                  <View class="flex-row items-center gap-2">
                    <Button
                      onPress={handleConfirmResetKey}
                      class="rounded-lg bg-destructive px-3 py-1.5 transition active:opacity-80"
                    >
                      <Text class="text-xs font-medium text-white">
                        {isZh() ? "确认重置" : "Confirm Reset"}
                      </Text>
                    </Button>
                    <Button
                      onPress={() => confirmResetKey.set(false)}
                      class="rounded-lg border border-line bg-raised px-3 py-1.5 transition active:bg-accent"
                    >
                      <Text class="text-xs font-medium text-foreground">
                        {isZh() ? "取消" : "Cancel"}
                      </Text>
                    </Button>
                  </View>
                </View>
              ) : (
                <View class="flex-row items-center justify-between gap-4">
                  <View class="min-w-0 flex-1 gap-0.5">
                    <Text class="text-xs font-medium text-foreground">
                      {isZh() ? "重置群组密钥" : "Reset Group Key"}
                    </Text>
                    <Text class="text-[11px] text-muted-foreground">
                      {isZh()
                        ? "轮换群组主密钥并吊销所有历史凭证（需重新配对）。"
                        : "Rotate the group key and require all devices to re-pair."}
                    </Text>
                  </View>
                  <Button
                    onPress={() => confirmResetKey.set(true)}
                    class="shrink-0 rounded-lg border border-destructive/40 bg-raised px-3 py-1.5 transition active:bg-danger-soft"
                  >
                    <Text class="text-xs font-medium text-destructive">
                      {isZh() ? "重置密钥" : "Reset Key"}
                    </Text>
                  </Button>
                </View>
              )}
            </View>
          </View>
        ) : null}
      </View>
    </View>
  );
}
