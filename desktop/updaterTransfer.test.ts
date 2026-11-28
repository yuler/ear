import { expect, test } from "nsh/test";
import { formatSpeed } from "./library/download";
import {
  advanceUpdateSpeed,
  formatUpdateTransferLine,
  formatUpdateVersionLine,
} from "./updaterTransfer";

const mb = (n: number) => Math.round(n * 1024 * 1024);

test("formatUpdateVersionLine appends manifest size when the package reports one", () => {
  expect(formatUpdateVersionLine("0.0.24", "0.0.25", mb(12.4))).toBe(
    "当前版本 v0.0.24 → v0.0.25 · 12.4 MB",
  );
  expect(formatUpdateVersionLine("0.0.24", "0.0.25", null)).toBe(
    "当前版本 v0.0.24 → v0.0.25",
  );
  expect(formatUpdateVersionLine("0.0.24", "0.0.25", 0)).toBe(
    "当前版本 v0.0.24 → v0.0.25",
  );
});

test("formatUpdateTransferLine shows received over total and speed", () => {
  expect(formatUpdateTransferLine(mb(12.4), mb(48), 0)).toBe(
    "12.4 MB / 48.0 MB",
  );
  expect(formatUpdateTransferLine(mb(12.4), mb(48), mb(3.2))).toBe(
    "12.4 MB / 48.0 MB · 3.2 MB/s",
  );
  expect(formatUpdateTransferLine(mb(10), null, 0)).toBe("10.0 MB");
  expect(formatUpdateTransferLine(mb(10), null, mb(3.2))).toBe(
    "10.0 MB · 3.2 MB/s",
  );
  expect(formatUpdateTransferLine(0, mb(48), mb(3.2))).toBe(
    "0 KB / 48.0 MB · 3.2 MB/s",
  );
});

test("advanceUpdateSpeed stays at 0 until a full second of samples", () => {
  let step = advanceUpdateSpeed([], 0, 0);
  expect(step.speedBps).toBe(0);

  step = advanceUpdateSpeed(step.samples, 500, mb(1));
  expect(step.speedBps).toBe(0);

  step = advanceUpdateSpeed(step.samples, 1000, mb(3.2));
  expect(formatSpeed(step.speedBps)).toBe("3.2 MB/s");

  step = advanceUpdateSpeed(step.samples, 2000, mb(4.2));
  expect(formatSpeed(step.speedBps)).toBe("1.0 MB/s");
  expect(step.samples[0]?.at).toBe(1000);

  step = advanceUpdateSpeed(step.samples, 3000, mb(3));
  expect(step.speedBps).toBe(0);
});
