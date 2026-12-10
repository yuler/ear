import { deflateSync } from "node:zlib";

// Pure-TS PNG generator (RGBA) for crisp Ear extension icons in both muted and active brand blue.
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

export function renderEarIconPng(size: number, active: boolean): Uint8Array {
  const rgba = new Uint8Array(size * size * 4);
  const bg = active ? [47, 124, 246] : [113, 113, 122]; // #2f7cf6 vs #71717a
  const fg = [255, 255, 255];
  const r = size * 0.24;

  const insideRoundedRect = (x: number, y: number): boolean => {
    const dx = Math.max(r - x, 0, x - (size - 1 - r));
    const dy = Math.max(r - y, 0, y - (size - 1 - r));
    return dx * dx + dy * dy <= r * r;
  };

  // Simple stylized "E" glyph in normalized [0..1] coordinates
  const insideE = (nx: number, ny: number): boolean => {
    const left = nx >= 0.30 && nx <= 0.43 && ny >= 0.24 && ny <= 0.76;
    const top = nx >= 0.30 && nx <= 0.72 && ny >= 0.24 && ny <= 0.36;
    const mid = nx >= 0.30 && nx <= 0.65 && ny >= 0.44 && ny <= 0.56;
    const bot = nx >= 0.30 && nx <= 0.72 && ny >= 0.64 && ny <= 0.76;
    return left || top || mid || bot;
  };

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const idx = (y * size + x) * 4;
      if (!insideRoundedRect(x + 0.5, y + 0.5)) {
        rgba[idx + 3] = 0;
        continue;
      }
      const nx = (x + 0.5) / size;
      const ny = (y + 0.5) / size;
      const col = insideE(nx, ny) ? fg : bg;
      rgba[idx] = col[0];
      rgba[idx + 1] = col[1];
      rgba[idx + 2] = col[2];
      rgba[idx + 3] = 255;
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
