import { Canvas, Text, View } from "nsh";
import { Button } from "nsh/base";
import { encodeQr } from "../mirror/qr";
import {
  formatEndpointUrl,
  type DeviceEndpoint,
  type EndpointKind,
  type MirrorDevice,
} from "../mirror/service";

export function formatCountdown(expiresAtSec: number, nowSec: number): string {
  const left = Math.max(0, expiresAtSec - nowSec);
  const m = Math.floor(left / 60);
  const s = left % 60;
  return `${m}:${String(s).padStart(2, "0")}`;
}

export function endpointBadge(
  kind: EndpointKind,
  isZh: boolean,
): { label: string; cls: string } {
  switch (kind) {
    case "bonjour":
      return { label: "Bonjour", cls: "bg-brand-soft text-brand" };
    case "tailscale":
      return { label: "Tailscale", cls: "bg-ready-soft text-ready" };
    case "manual":
      return { label: isZh ? "自定义" : "Custom", cls: "bg-amber-soft text-amber" };
    default:
      return { label: "LAN", cls: "bg-raised text-muted-foreground" };
  }
}

export function QrCodeCanvas(props: { value: () => string; size?: number }) {
  const boxSize = props.size ?? 144;
  return (
    <View
      style={{ width: boxSize, height: boxSize }}
      class="items-center justify-center rounded-xl border border-line bg-white p-2"
    >
      <Canvas
        style={{ width: boxSize - 16, height: boxSize - 16 }}
        draw={(cx, canvasSize) => {
          const text = props.value();
          cx.fillStyle = "#ffffff";
          cx.fillRect(0, 0, canvasSize.width, canvasSize.height);
          if (!text) return;
          const qr = encodeQr(text);
          const quiet = 2;
          const total = qr.size + quiet * 2;
          const cell = Math.min(canvasSize.width, canvasSize.height) / total;
          const ox = (canvasSize.width - cell * total) / 2;
          const oy = (canvasSize.height - cell * total) / 2;
          cx.fillStyle = "#0a0a0a";
          for (let r = 0; r < qr.size; r++) {
            for (let c = 0; c < qr.size; c++) {
              if (qr.modules[r * qr.size + c]) {
                cx.fillRect(
                  ox + (c + quiet) * cell,
                  oy + (r + quiet) * cell,
                  Math.ceil(cell),
                  Math.ceil(cell),
                );
              }
            }
          }
        }}
      />
    </View>
  );
}

export function EndpointRow(props: { endpoint: DeviceEndpoint; isZh: boolean }) {
  const badge = endpointBadge(props.endpoint.kind, props.isZh);
  return (
    <View class="flex-row items-center justify-between gap-2 rounded-lg border border-line bg-well px-2.5 py-1.5">
      <View class="min-w-0 flex-1 flex-row items-center gap-2">
        <View class={`shrink-0 rounded-full px-2 py-0.5 ${badge.cls}`}>
          <Text class="text-[10px] font-semibold">{badge.label}</Text>
        </View>
        <Text class="min-w-0 flex-1 truncate font-mono text-[11px] text-foreground select-text">
          {formatEndpointUrl(props.endpoint)}
        </Text>
      </View>
      {props.endpoint.label ? (
        <Text class="shrink-0 text-[10px] text-muted-foreground">
          {props.endpoint.label}
        </Text>
      ) : null}
    </View>
  );
}

export function DeviceRow(props: {
  device: MirrorDevice;
  isZh: boolean;
  onRemove: () => void;
}) {
  const d = props.device;
  const statusText = d.online
    ? d.background
      ? props.isZh
        ? "后台"
        : "Background"
      : props.isZh
        ? "在线"
        : "Online"
    : props.isZh
      ? "离线"
      : "Offline";
  const statusClass = d.online
    ? "bg-ready-soft text-ready"
    : "bg-raised text-muted-foreground";
  const roleLabel = d.role === "hub" ? "Hub" : "Mobile";
  const roleClass =
    d.role === "hub" ? "bg-brand-soft text-brand" : "bg-raised text-muted-foreground";

  return (
    <View class="flex-row items-center justify-between gap-3 rounded-xl border border-line bg-well px-3 py-2.5">
      <View class="min-w-0 flex-1 gap-0.5">
        <View class="flex-row flex-wrap items-center gap-1.5">
          <Text class="text-xs font-semibold text-foreground">{d.name}</Text>
          <View class={`rounded-full px-1.5 py-0.5 ${roleClass}`}>
            <Text class="text-[10px] font-medium">{roleLabel}</Text>
          </View>
          <View class={`rounded-full px-2 py-0.5 ${statusClass}`}>
            <Text class="text-[10px] font-semibold">{statusText}</Text>
          </View>
        </View>
        <Text class="font-mono text-[11px] text-muted-foreground">
          {props.isZh ? "已镜像" : "Synced"} {d.syncedCount}/{d.totalCount}
        </Text>
      </View>
      <Button
        onPress={props.onRemove}
        class="rounded-lg border border-line bg-raised px-2.5 py-1 transition active:bg-accent"
      >
        <Text class="text-[11px] font-medium text-destructive">
          {props.isZh ? "移除 / 吊销" : "Revoke"}
        </Text>
      </Button>
    </View>
  );
}
