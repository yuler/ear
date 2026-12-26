import { deflateSync } from "node:zlib";

// Pure-TS PNG generator (RGBA) rendering the official Ear website logo (website/public/favicon.svg)
// with 4x4 supersampled anti-aliasing for both active (YouTube) and muted (inactive) states.
const CRC_TABLE = new Uint32Array(256);
for (let n = 0; n < 256; n++) {
  let c = n;
  for (let k = 0; k < 8; k++) c = (c & 1) ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  CRC_TABLE[n] = c >>> 0;
}

function crc32(buf: Uint8Array): number {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function chunk(type: string, data: Uint8Array): Uint8Array {
  const out = new Uint8Array(12 + data.length);
  const view = new DataView(out.buffer);
  view.setUint32(0, data.length, false);
  for (let i = 0; i < 4; i++) out[4 + i] = type.charCodeAt(i);
  out.set(data, 8);
  view.setUint32(8 + data.length, crc32(out.subarray(4, 8 + data.length)), false);
  return out;
}

/** Distance from point (px, py) to rounded rectangle centered at (16, 16) with half-size (16, 16) and radius r. */
function sdRoundedBox(px: number, py: number, half: number, r: number): number {
  const qx = Math.abs(px - 16) - (half - r);
  const qy = Math.abs(py - 16) - (half - r);
  const outDist = Math.hypot(Math.max(qx, 0), Math.max(qy, 0));
  const inDist = Math.min(Math.max(qx, qy), 0);
  return outDist + inDist - r;
}

/** Distance from point (px, py) to line segment (ax, ay)-(bx, by). */
function distSegment(px: number, py: number, ax: number, ay: number, bx: number, by: number): number {
  const vx = bx - ax;
  const vy = by - ay;
  const wx = px - ax;
  const wy = py - ay;
  const lenSq = vx * vx + vy * vy;
  const t = lenSq > 0 ? Math.max(0, Math.min(1, (wx * vx + wy * vy) / lenSq)) : 0;
  return Math.hypot(px - (ax + t * vx), py - (ay + t * vy));
}

/**
 * Distance from point (px, py) to circular arc centered at (cx, cy) with radius R.
 * Arc covers angles where `inArc(angle)` is true, with round caps at endpoints (a0, a1).
 */
function distArc(
  px: number,
  py: number,
  cx: number,
  cy: number,
  radius: number,
  a0: number,
  a1: number,
  inArc: (angle: number) => boolean,
): number {
  const dx = px - cx;
  const dy = py - cy;
  const ang = Math.atan2(dy, dx);
  if (inArc(ang)) {
    return Math.abs(Math.hypot(dx, dy) - radius);
  }
  const d0 = Math.hypot(px - (cx + radius * Math.cos(a0)), py - (cy + radius * Math.sin(a0)));
  const d1 = Math.hypot(px - (cx + radius * Math.cos(a1)), py - (cy + radius * Math.sin(a1)));
  return Math.min(d0, d1);
}

// Geometry in 32x32 viewBox matching website/public/favicon.svg (translate(4, 4) on 24x24):
// - Center: (15, 16)
// - White ear loop: H segment (9,16)-(21,16) + R=6 arc from 0 CCW (large-arc) to +45° (PI/4)
// - Blue wave arc: R=10 arc from -35° to +35°
const CX = 15;
const CY = 16;
const EAR_R = 6;
const EAR_END_ANGLE = Math.PI / 4; // +45° (15.24 + 4, 16.24 + 4)
const WAVE_R = 10;
const WAVE_HALF_ANGLE = Math.atan2(5.74, 8.19); // ~35.03°
const HALF_STROKE = 2.35 / 2;

function distEarLoop(px: number, py: number): number {
  const dBar = distSegment(px, py, 9, 16, 21, 16);
  // Arc excludes (0, +PI/4) gap on the bottom-right; includes everything else
  const dLoop = distArc(px, py, CX, CY, EAR_R, 0, EAR_END_ANGLE, (a) => !(a > 0 && a < EAR_END_ANGLE));
  return Math.min(dBar, dLoop);
}

function distWaveArc(px: number, py: number): number {
  return distArc(
    px,
    py,
    CX,
    CY,
    WAVE_R,
    -WAVE_HALF_ANGLE,
    WAVE_HALF_ANGLE,
    (a) => a >= -WAVE_HALF_ANGLE && a <= WAVE_HALF_ANGLE,
  );
}

function blendOver(
  dstR: number,
  dstG: number,
  dstB: number,
  dstA: number,
  srcR: number,
  srcG: number,
  srcB: number,
  srcA: number,
): [number, number, number, number] {
  const outA = srcA + dstA * (1 - srcA);
  if (outA <= 0) return [0, 0, 0, 0];
  return [
    (srcR * srcA + dstR * dstA * (1 - srcA)) / outA,
    (srcG * srcA + dstG * dstA * (1 - srcA)) / outA,
    (srcB * srcA + dstB * dstA * (1 - srcA)) / outA,
    outA,
  ];
}

export function renderEarIconPng(size: number, active: boolean, dev = false): Uint8Array {
  const rgba = new Uint8Array(size * size * 4);
  const bg = active ? [24, 24, 27] : [45, 45, 50]; // #18181b vs muted zinc
  const borderAlpha = active ? 0.14 : 0.1;
  const earCol = active ? [255, 255, 255] : [180, 180, 188];
  const waveCol = active ? [47, 124, 246] : [122, 122, 132]; // #2f7cf6 vs muted zinc
  const devRibbonCol = [245, 158, 11]; // #f59e0b amber matching Desktop DevRibbon
  const devEdgeCol = [253, 224, 71]; // #fde047 subtle highlight edge

  // Slightly thicken stroke at 16px so the mark stays crisp on toolbars
  const strokeHalf = size <= 16 ? HALF_STROKE * 1.25 : HALF_STROKE;
  const ss = 4; // 4x4 supersampling

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      let accR = 0;
      let accG = 0;
      let accB = 0;
      let accA = 0;

      for (let sy = 0; sy < ss; sy++) {
        for (let sx = 0; sx < ss; sx++) {
          const px = ((x + (sx + 0.5) / ss) / size) * 32;
          const py = ((y + (sy + 0.5) / ss) / size) * 32;

          const boxSd = sdRoundedBox(px, py, 16, 8);
          if (boxSd > 0) continue;

          let r = bg[0];
          let g = bg[1];
          let b = bg[2];
          let a = 1;

          // Subtle 1px inner border matching favicon.svg
          if (boxSd > -1.0) {
            [r, g, b, a] = blendOver(r, g, b, a, 255, 255, 255, borderAlpha);
          }

          if (distEarLoop(px, py) <= strokeHalf) {
            [r, g, b, a] = blendOver(r, g, b, a, earCol[0], earCol[1], earCol[2], 1);
          } else if (distWaveArc(px, py) <= strokeHalf) {
            [r, g, b, a] = blendOver(r, g, b, a, waveCol[0], waveCol[1], waveCol[2], 1);
          }

          // Top-right diagonal amber DEV ribbon (matching Desktop DevRibbon.tsx)
          if (dev) {
            const diag = px - py; // 32 at the top-right corner
            if (diag >= 13 && diag <= 22) {
              const isEdge = diag < 14 || diag > 21;
              const col = isEdge ? devEdgeCol : devRibbonCol;
              [r, g, b, a] = blendOver(r, g, b, a, col[0], col[1], col[2], 0.96);
            }
          }

          accR += r * a;
          accG += g * a;
          accB += b * a;
          accA += a;
        }
      }

      const samples = ss * ss;
      const idx = (y * size + x) * 4;
      if (accA > 0) {
        rgba[idx] = Math.round(accR / accA);
        rgba[idx + 1] = Math.round(accG / accA);
        rgba[idx + 2] = Math.round(accB / accA);
        rgba[idx + 3] = Math.round((accA / samples) * 255);
      } else {
        rgba[idx + 3] = 0;
      }
    }
  }

  const stride = size * 4 + 1;
  const raw = new Uint8Array(stride * size);
  for (let y = 0; y < size; y++) {
    raw[y * stride] = 0; // filter None
    raw.set(rgba.subarray(y * size * 4, (y + 1) * size * 4), y * stride + 1);
  }

  const ihdr = new Uint8Array(13);
  const ihdrView = new DataView(ihdr.buffer);
  ihdrView.setUint32(0, size, false);
  ihdrView.setUint32(4, size, false);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // RGBA
  const idat = deflateSync(raw);

  const sig = new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10]);
  const parts = [sig, chunk("IHDR", ihdr), chunk("IDAT", idat), chunk("IEND", new Uint8Array(0))];
  const total = parts.reduce((acc, p) => acc + p.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const p of parts) {
    out.set(p, offset);
    offset += p.length;
  }
  return out;
}
