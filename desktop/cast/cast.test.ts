import { describe, expect, test } from "nsh/test";
import {
  mergeCastDeviceList,
  parseCastEventLine,
  type CastDevice,
} from "./service";

const tvA: CastDevice = {
  id: "uuid:tv-a",
  name: "Living Room Mi TV",
  host: "192.168.1.50",
  location: "http://192.168.1.50:49152/desc.xml",
  avTransportUrl: "http://192.168.1.50:49152/AVTransport/control",
  renderingControlUrl: "http://192.168.1.50:49152/RenderingControl/control",
};

const tvB: CastDevice = {
  id: "uuid:tv-b",
  name: "Bedroom Sony TV",
  host: "192.168.1.60",
  location: "http://192.168.1.60:49152/desc.xml",
  avTransportUrl: "http://192.168.1.60:49152/AVTransport/control",
  renderingControlUrl: null,
};

describe("cast service helpers", () => {
  test("parses valid NDJSON daemon events and ignores non-JSON", () => {
    expect(parseCastEventLine("debug line")).toBeNull();
    expect(
      parseCastEventLine(
        JSON.stringify({ v: 1, type: "ready", host: "192.168.1.10", port: 54321 }),
      ),
    ).toEqual({ type: "ready", host: "192.168.1.10", port: 54321 });

    expect(
      parseCastEventLine(
        JSON.stringify({ v: 1, type: "devices", devices: [tvA] }),
      ),
    ).toEqual({ type: "devices", devices: [tvA] });

    expect(
      parseCastEventLine(
        JSON.stringify({ v: 1, type: "error", message: "TV unreachable" }),
      ),
    ).toEqual({ type: "error", message: "TV unreachable" });
  });

  test("places remembered TV first and deduplicates live discoveries", () => {
    const merged = mergeCastDeviceList([tvB, tvA], tvA);
    expect(merged.map((d) => d.id)).toEqual(["uuid:tv-a", "uuid:tv-b"]);

    const withOfflineRemembered = mergeCastDeviceList([tvB], tvA);
    expect(withOfflineRemembered.map((d) => d.id)).toEqual([
      "uuid:tv-a",
      "uuid:tv-b",
    ]);
  });
});
