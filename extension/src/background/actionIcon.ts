import { ext } from "../shared/browser";

/**
 * Toolbar icon with download state drawn into the image itself. Chrome's badge has a fixed,
 * oversized font, so progress / done / error live inside the icon instead.
 */
export type IconOverlay =
  | { kind: "progress"; percent: number }
  | { kind: "done" }
  | { kind: "error" };

const SIZES = [16, 32] as const;
const bitmaps = new Map<string, Promise<ImageBitmap>>();

function loadBitmap(path: string): Promise<ImageBitmap> {
  let p = bitmaps.get(path);
  if (!p) {
    p = fetch(ext.runtime.getURL(path))
      .then((r) => r.blob())
      .then((b) => createImageBitmap(b));
    p.catch(() => bitmaps.delete(path));
    bitmaps.set(path, p);
  }
  return p;
}

function drawBar(ctx: OffscreenCanvasRenderingContext2D, size: number, percent: number) {
  const h = Math.max(3, Math.round(size * 0.19));
  const x = Math.round(size * 0.06);
  const w = size - x * 2;
  const y = size - h - Math.round(size * 0.02);
  ctx.fillStyle = "rgba(9, 9, 11, 0.85)";
  ctx.beginPath();
  ctx.roundRect(x, y, w, h, h / 2);
  ctx.fill();
  const inner = Math.max(1, Math.round(h * 0.22));
  const fillW = Math.max(h - inner * 2, ((w - inner * 2) * Math.min(100, Math.max(0, percent))) / 100);
  ctx.fillStyle = "#3b82f6";
  ctx.beginPath();
  ctx.roundRect(x + inner, y + inner, fillW, h - inner * 2, (h - inner * 2) / 2);
  ctx.fill();
}

function drawDot(ctx: OffscreenCanvasRenderingContext2D, size: number, color: string, glyph: "check" | "bang") {
  const r = size * 0.18;
  const cx = size - r - size * 0.02;
  const cy = size - r - size * 0.02;
  ctx.fillStyle = "#09090b";
  ctx.beginPath();
  ctx.arc(cx, cy, r + Math.max(1, size * 0.05), 0, Math.PI * 2);
  ctx.fill();
  ctx.fillStyle = color;
  ctx.beginPath();
  ctx.arc(cx, cy, r, 0, Math.PI * 2);
  ctx.fill();
  ctx.strokeStyle = "#ffffff";
  ctx.lineWidth = Math.max(1.2, size * 0.065);
  ctx.lineCap = "round";
  ctx.lineJoin = "round";
  ctx.beginPath();
  if (glyph === "check") {
    ctx.moveTo(cx - r * 0.45, cy + r * 0.02);
    ctx.lineTo(cx - r * 0.1, cy + r * 0.36);
    ctx.lineTo(cx + r * 0.48, cy - r * 0.34);
  } else {
    ctx.moveTo(cx, cy - r * 0.45);
    ctx.lineTo(cx, cy + r * 0.08);
    ctx.moveTo(cx, cy + r * 0.45);
    ctx.lineTo(cx, cy + r * 0.46);
  }
  ctx.stroke();
}

export async function renderActionIcon(
  icons: Record<number, string>,
  overlay: IconOverlay,
): Promise<Record<number, ImageData>> {
  const out: Record<number, ImageData> = {};
  for (const size of SIZES) {
    const base = await loadBitmap(icons[size]);
    const canvas = new OffscreenCanvas(size, size);
    const ctx = canvas.getContext("2d")!;
    ctx.drawImage(base, 0, 0, size, size);
    if (overlay.kind === "progress") drawBar(ctx, size, overlay.percent);
    else if (overlay.kind === "done") drawDot(ctx, size, "#22c55e", "check");
    else drawDot(ctx, size, "#ef4444", "bang");
    out[size] = ctx.getImageData(0, 0, size, size);
  }
  return out;
}
