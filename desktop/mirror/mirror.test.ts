import { expect, test } from "nsh/test";
import { encodeQr } from "./qr";
import { formatEndpointUrl, parseServeEventLine } from "./service";

test("encodeQr produces valid QR matrix with finder patterns for ear://pair URLs", () => {
  const url = "ear://pair?transport=lan&host=192.168.1.42&port=7890&code=4821&name=Home%20Mac";
  const qr = encodeQr(url);
  expect(qr.version).toBeGreaterThanOrEqual(4);
  expect(qr.size).toBe(17 + qr.version * 4);
  expect(qr.modules.length).toBe(qr.size * qr.size);

  const at = (r: number, c: number) => qr.modules[r * qr.size + c];
  // Top-left 7x7 finder outer border & center 3x3 dark core
  expect(at(0, 0)).toBe(true);
  expect(at(0, 6)).toBe(true);
  expect(at(6, 0)).toBe(true);
  expect(at(3, 3)).toBe(true);
  expect(at(1, 1)).toBe(false);
  // Top-right & bottom-left finder centers
  expect(at(3, qr.size - 4)).toBe(true);
  expect(at(qr.size - 4, 3)).toBe(true);
  // Dark module at (size - 8, 8)
  expect(at(qr.size - 8, 8)).toBe(true);
});

test("parseServeEventLine parses ready, state, and error NDJSON lines", () => {
  const ready = parseServeEventLine(
    JSON.stringify({
      v: 1,
      type: "ready",
      state: {
        serverId: "srv-1",
        serverName: "Home Mac",
        shortName: "Home",
        host: "192.168.1.10",
        port: 7890,
        code: "1234",
        codeExpiresAt: 1700000120,
        pairUrl: "ear://pair?transport=lan&host=192.168.1.10&port=7890&code=1234",
        libraryCount: 3,
        devices: [],
      },
    }),
  );
  expect(ready?.type).toBe("ready");
  if (ready?.type === "ready") {
    expect(ready.state.code).toBe("1234");
    expect(ready.state.libraryCount).toBe(3);
  }

  const err = parseServeEventLine(JSON.stringify({ type: "error", message: "port busy" }));
  expect(err?.type).toBe("error");
  expect(parseServeEventLine("plain log line")).toBe(null);
});

test("parseServeEventLine parses v2 Group snapshot with endpoints, roles, and revokedDeviceIds", () => {
  const v2Url =
    "ear://group/join?v=2&gid=grp_0123456789abcdef&h=192.168.1.10&p=32783&c=4829&name=Home%20Mac";
  const line = JSON.stringify({
    v: 2,
    type: "state",
    state: {
      serverId: "srv-hub-1",
      serverName: "Home Mac",
      shortName: "Home",
      host: "192.168.1.10",
      port: 32783,
      code: "4829",
      codeExpiresAt: 1700000300,
      pairUrl: v2Url,
      libraryCount: 12,
      groupId: "grp_0123456789abcdef",
      groupName: "Yule's Devices",
      groupKeyVersion: 2,
      role: "hub",
      endpoints: [
        { kind: "lan", scheme: "http", host: "192.168.1.10", port: 32783, label: "en0" },
        { kind: "tailscale", scheme: "http", host: "100.64.1.22", port: 32783, label: "utun4" },
        { kind: "manual", scheme: "https", host: "ear.example.com", port: 443, label: null },
      ],
      manualEndpoint: "https://ear.example.com",
      revokedDeviceIds: ["dev-old-1"],
      devices: [
        {
          id: "dev-ios-1",
          name: "iPhone 16 Pro",
          pairedAt: 1700000000,
          lastSeenAt: 1700000200,
          syncedCount: 10,
          totalCount: 12,
          background: false,
          online: true,
          role: "mobile",
          endpoints: [
            { kind: "lan", scheme: "http", host: "192.168.1.55", port: 32783 },
          ],
        },
      ],
    },
  });

  const ev = parseServeEventLine(line);
  expect(ev?.type).toBe("state");
  if (ev?.type === "state") {
    expect(ev.state.groupId).toBe("grp_0123456789abcdef");
    expect(ev.state.groupName).toBe("Yule's Devices");
    expect(ev.state.groupKeyVersion).toBe(2);
    expect(ev.state.role).toBe("hub");
    expect(ev.state.manualEndpoint).toBe("https://ear.example.com");
    expect(ev.state.revokedDeviceIds).toEqual(["dev-old-1"]);
    expect(ev.state.endpoints?.length).toBe(3);
    expect(ev.state.endpoints?.map((e) => e.kind)).toEqual(["lan", "tailscale", "manual"]);
    expect(formatEndpointUrl(ev.state.endpoints![0]!)).toBe("http://192.168.1.10:32783");
    expect(formatEndpointUrl(ev.state.endpoints![2]!)).toBe("https://ear.example.com");
    expect(ev.state.devices[0]?.role).toBe("mobile");
    expect(ev.state.devices[0]?.endpoints?.length).toBe(1);
  }

  const qr = encodeQr(v2Url);
  expect(qr.size).toBe(17 + qr.version * 4);
  expect(qr.modules.length).toBe(qr.size * qr.size);
});
