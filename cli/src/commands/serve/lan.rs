//! Pick the IPv4 address a phone on the same Wi-Fi can actually reach.
//!
//! A UDP connect to a public address reports whichever interface the tunnel
//! stole (Mihomo's `22.0.0.0`, Tailscale, …). Pairing needs the home LAN
//! address instead, so virtual interfaces are ignored.

use serde::{Deserialize, Serialize};
use std::net::{Ipv4Addr, UdpSocket};

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Hash)]
#[serde(rename_all = "camelCase")]
pub enum EndpointKind {
    Bonjour,
    Lan,
    Tailscale,
    Manual,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DeviceEndpoint {
    pub kind: EndpointKind,
    pub scheme: String,
    pub host: String,
    pub port: u16,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub label: Option<String>,
}

#[derive(Clone, Debug)]
struct LanCandidate {
    name: String,
    ip: Ipv4Addr,
    is_up: bool,
    is_loopback: bool,
    is_point_to_point: bool,
}

pub fn detect_lan_ip() -> String {
    choose_lan_ip(&list_candidates(), default_iface().as_deref(), probe_udp())
}

pub fn detect_tailscale_ip() -> Option<String> {
    choose_tailscale_ip(&list_candidates())
}

fn choose_tailscale_ip(candidates: &[LanCandidate]) -> Option<String> {
    candidates
        .iter()
        .filter(|c| c.is_up && !c.is_loopback && is_tailscale_cgnat(c.ip))
        .min_by_key(|c| (tailscale_iface_rank(&c.name), c.name.clone(), c.ip.octets()))
        .map(|c| c.ip.to_string())
}

fn is_tailscale_cgnat(ip: Ipv4Addr) -> bool {
    matches!(ip.octets(), [100, 64..=127, _, _])
}

fn tailscale_iface_rank(name: &str) -> u8 {
    let lower = name.to_ascii_lowercase();
    if lower.starts_with("tailscale") {
        0
    } else if lower.starts_with("utun") {
        1
    } else if lower.starts_with("wg") {
        2
    } else {
        3
    }
}

/// Parse an explicit manual endpoint URL (`http://` or `https://`).
/// Defaults to port 80 for `http` and 443 for `https` when omitted.
pub fn parse_manual_endpoint(raw: &str) -> Option<DeviceEndpoint> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    let lower = trimmed.to_ascii_lowercase();
    let (scheme, default_port, rest) = if lower.starts_with("https://") {
        ("https".to_string(), 443u16, &trimmed[8..])
    } else if lower.starts_with("http://") {
        ("http".to_string(), 80u16, &trimmed[7..])
    } else {
        return None;
    };

    let authority = rest.split(['/', '?', '#']).next().unwrap_or("").trim();
    if authority.is_empty()
        || authority.contains('@')
        || authority.chars().any(char::is_whitespace)
    {
        return None;
    }

    let (host, port) = if let Some(after_open) = authority.strip_prefix('[') {
        let close_idx = after_open.find(']')?;
        let host_part = &after_open[..close_idx];
        let trailing = &after_open[close_idx + 1..];
        if host_part.is_empty() {
            return None;
        }
        let port = if trailing.is_empty() {
            default_port
        } else if let Some(port_str) = trailing.strip_prefix(':') {
            let p: u16 = port_str.parse().ok()?;
            if p == 0 {
                return None;
            }
            p
        } else {
            return None;
        };
        (host_part.to_string(), port)
    } else if let Some((h, p_str)) = authority.rsplit_once(':') {
        if h.is_empty() || h.contains(':') {
            return None;
        }
        let p: u16 = p_str.parse().ok()?;
        if p == 0 {
            return None;
        }
        (h.to_string(), p)
    } else {
        (authority.to_string(), default_port)
    };

    if host.is_empty() {
        return None;
    }

    Some(DeviceEndpoint {
        kind: EndpointKind::Manual,
        scheme,
        host,
        port,
        label: Some("Manual".to_string()),
    })
}

pub fn build_server_endpoints(
    lan_host: &str,
    port: u16,
    tailscale_ip: Option<&str>,
    manual_url: Option<&str>,
) -> Vec<DeviceEndpoint> {
    let mut endpoints = Vec::new();
    let trimmed_lan = lan_host.trim();
    if !trimmed_lan.is_empty() {
        endpoints.push(DeviceEndpoint {
            kind: EndpointKind::Lan,
            scheme: "http".to_string(),
            host: trimmed_lan.to_string(),
            port,
            label: Some("LAN".to_string()),
        });
    }
    if let Some(ts) = tailscale_ip.map(str::trim).filter(|s| !s.is_empty()) {
        endpoints.push(DeviceEndpoint {
            kind: EndpointKind::Tailscale,
            scheme: "http".to_string(),
            host: ts.to_string(),
            port,
            label: Some("Tailscale".to_string()),
        });
    }
    if let Some(manual) = manual_url.and_then(parse_manual_endpoint) {
        endpoints.push(manual);
    }
    endpoints
}

fn choose_lan_ip(
    candidates: &[LanCandidate],
    default_iface: Option<&str>,
    udp_ip: Option<Ipv4Addr>,
) -> String {
    let usable: Vec<&LanCandidate> = candidates.iter().filter(|c| is_usable(c)).collect();

    if let Some(ip) = udp_ip {
        if let Some(found) = usable.iter().find(|c| c.ip == ip) {
            return found.ip.to_string();
        }
    }

    if let Some(best) = usable.iter().min_by_key(|c| rank(c, default_iface)) {
        return best.ip.to_string();
    }

    if let Some(ip) = udp_ip.filter(|ip| is_rfc1918(*ip)) {
        return ip.to_string();
    }
    "127.0.0.1".to_string()
}

fn is_usable(c: &LanCandidate) -> bool {
    c.is_up
        && !c.is_loopback
        && !c.is_point_to_point
        && !is_virtual_name(&c.name)
        && is_rfc1918(c.ip)
}

fn rank(c: &LanCandidate, default_iface: Option<&str>) -> (u8, u8, String, [u8; 4]) {
    let on_default = if default_iface.is_some_and(|name| name == c.name) {
        0
    } else {
        1
    };
    (on_default, class_rank(c.ip), c.name.clone(), c.ip.octets())
}

fn class_rank(ip: Ipv4Addr) -> u8 {
    match ip.octets() {
        [192, 168, ..] => 0,
        [10, ..] => 1,
        _ => 2,
    }
}

fn is_rfc1918(ip: Ipv4Addr) -> bool {
    match ip.octets() {
        [10, ..] => true,
        [172, second, ..] => (16..=31).contains(&second),
        [192, 168, ..] => true,
        _ => false,
    }
}

fn is_virtual_name(name: &str) -> bool {
    let name = name.to_ascii_lowercase();
    const PREFIXES: &[&str] = &[
        "docker",
        "br-",
        "veth",
        "virbr",
        "cni",
        "flannel",
        "podman",
        "vnet",
        "vmnet",
        "vboxnet",
        "tun",
        "tap",
        "utun",
        "wg",
        "tailscale",
        "zt",
        "mihomo",
        "clash",
        "awdl",
        "llw",
        "gif",
        "stf",
        "ipsec",
        "ppp",
        "nordlynx",
        "zerotier",
    ];
    PREFIXES.iter().any(|prefix| name.starts_with(prefix))
}

fn probe_udp() -> Option<Ipv4Addr> {
    let sock = UdpSocket::bind("0.0.0.0:0").ok()?;
    sock.connect("8.8.8.8:80").ok()?;
    match sock.local_addr().ok()?.ip() {
        std::net::IpAddr::V4(ip) if !ip.is_loopback() && !ip.is_unspecified() => Some(ip),
        _ => None,
    }
}

#[cfg(unix)]
fn list_candidates() -> Vec<LanCandidate> {
    use std::ffi::{c_char, c_int, c_uint, CStr};
    use std::ptr;

    const IFF_UP: c_uint = 0x1;
    const IFF_LOOPBACK: c_uint = 0x8;
    const IFF_POINTOPOINT: c_uint = 0x10;

    #[repr(C)]
    struct IfAddrs {
        ifa_next: *mut IfAddrs,
        ifa_name: *const c_char,
        ifa_flags: c_uint,
        ifa_addr: *const u8,
        ifa_netmask: *const u8,
        ifa_dstaddr: *const u8,
        ifa_data: *mut std::ffi::c_void,
    }

    extern "C" {
        fn getifaddrs(ifap: *mut *mut IfAddrs) -> c_int;
        fn freeifaddrs(ifa: *mut IfAddrs);
    }

    let mut head: *mut IfAddrs = ptr::null_mut();
    if unsafe { getifaddrs(&mut head) } != 0 || head.is_null() {
        return Vec::new();
    }

    let mut out = Vec::new();
    let mut cur = head;
    while !cur.is_null() {
        let ifa = unsafe { &*cur };
        if let Some(ip) = ipv4_from_sockaddr(ifa.ifa_addr) {
            let name = if ifa.ifa_name.is_null() {
                String::new()
            } else {
                unsafe { CStr::from_ptr(ifa.ifa_name) }
                    .to_string_lossy()
                    .into_owned()
            };
            out.push(LanCandidate {
                name,
                ip,
                is_up: ifa.ifa_flags & IFF_UP != 0,
                is_loopback: ifa.ifa_flags & IFF_LOOPBACK != 0,
                is_point_to_point: ifa.ifa_flags & IFF_POINTOPOINT != 0,
            });
        }
        cur = ifa.ifa_next;
    }
    unsafe { freeifaddrs(head) };
    out
}

#[cfg(not(unix))]
fn list_candidates() -> Vec<LanCandidate> {
    Vec::new()
}

/// `sockaddr_in` stores the IPv4 address at byte offset 4 on both Linux and macOS.
#[cfg(unix)]
fn ipv4_from_sockaddr(sa: *const u8) -> Option<Ipv4Addr> {
    if sa.is_null() {
        return None;
    }
    let family = unsafe {
        if cfg!(any(target_os = "linux", target_os = "android")) {
            std::ptr::read_unaligned(sa as *const u16)
        } else {
            *sa.add(1) as u16
        }
    };
    if family != 2 {
        return None;
    }
    let octets = unsafe { std::ptr::read_unaligned(sa.add(4) as *const [u8; 4]) };
    Some(Ipv4Addr::from(octets))
}

#[cfg(any(target_os = "linux", target_os = "android"))]
fn default_iface() -> Option<String> {
    let text = std::fs::read_to_string("/proc/net/route").ok()?;
    let mut best: Option<(u32, String)> = None;
    for line in text.lines().skip(1) {
        let cols: Vec<&str> = line.split_whitespace().collect();
        if cols.len() < 7 || cols[1] != "00000000" {
            continue;
        }
        let metric = cols[6].parse::<u32>().unwrap_or(u32::MAX);
        if best
            .as_ref()
            .map(|(prev, _)| metric < *prev)
            .unwrap_or(true)
        {
            best = Some((metric, cols[0].to_string()));
        }
    }
    best.map(|(_, name)| name)
}

#[cfg(target_os = "macos")]
fn default_iface() -> Option<String> {
    let output = std::process::Command::new("route")
        .args(["-n", "get", "default"])
        .output()
        .ok()?;
    let text = String::from_utf8_lossy(&output.stdout);
    for line in text.lines() {
        let line = line.trim();
        if let Some(name) = line.strip_prefix("interface:") {
            let name = name.trim();
            if !name.is_empty() {
                return Some(name.to_string());
            }
        }
    }
    None
}

#[cfg(not(any(target_os = "linux", target_os = "android", target_os = "macos")))]
fn default_iface() -> Option<String> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn iface(name: &str, ip: &str) -> LanCandidate {
        LanCandidate {
            name: name.to_string(),
            ip: ip.parse().unwrap(),
            is_up: true,
            is_loopback: false,
            is_point_to_point: false,
        }
    }

    fn point_to_point(name: &str, ip: &str) -> LanCandidate {
        LanCandidate {
            is_point_to_point: true,
            ..iface(name, ip)
        }
    }

    #[test]
    fn prefers_home_lan_when_a_tunnel_hijacks_the_udp_probe() {
        let candidates = vec![
            point_to_point("Mihomo", "22.0.0.0"),
            iface("docker0", "172.17.0.1"),
            iface("br-638d6f7e3cad", "172.22.0.1"),
            point_to_point("tailscale0", "100.89.181.44"),
            iface("eno2", "192.168.20.189"),
        ];
        let udp = "22.0.0.0".parse().unwrap();
        assert_eq!(
            choose_lan_ip(&candidates, Some("eno2"), Some(udp)),
            "192.168.20.189"
        );
    }

    #[test]
    fn udp_probe_wins_when_it_matches_a_real_interface() {
        let candidates = vec![iface("eth0", "10.0.0.8"), iface("eth1", "192.168.1.9")];
        let udp = "10.0.0.8".parse().unwrap();
        assert_eq!(
            choose_lan_ip(&candidates, Some("eth1"), Some(udp)),
            "10.0.0.8"
        );
    }

    #[test]
    fn skips_tunnel_private_addresses() {
        let candidates = vec![
            point_to_point("tun0", "10.8.0.2"),
            iface("wlan0", "192.168.0.20"),
        ];
        assert_eq!(
            choose_lan_ip(&candidates, Some("tun0"), None),
            "192.168.0.20"
        );
    }

    #[test]
    fn falls_back_to_loopback_when_only_virtual_addresses_exist() {
        let candidates = vec![iface("docker0", "172.17.0.1"), iface("lo", "127.0.0.1")];
        let udp = "22.0.0.0".parse().unwrap();
        assert_eq!(choose_lan_ip(&candidates, None, Some(udp)), "127.0.0.1");
    }

    #[test]
    fn live_detect_returns_an_ipv4_address() {
        let ip: Ipv4Addr = detect_lan_ip().parse().expect("ipv4");
        assert!(!ip.is_unspecified());
        assert!(is_rfc1918(ip) || ip.is_loopback(), "got {ip}");
    }

    #[test]
    fn uses_ten_dot_when_that_is_the_default_lan() {
        let candidates = vec![iface("en0", "10.1.2.3"), iface("bridge100", "192.168.64.1")];
        assert_eq!(choose_lan_ip(&candidates, Some("en0"), None), "10.1.2.3");
    }

    #[test]
    fn detects_tailscale_cgnat_preferring_tailscale_then_utun_then_wg() {
        let candidates = vec![
            iface("eno2", "192.168.20.189"),
            point_to_point("utun4", "100.100.1.2"),
            point_to_point("tailscale0", "100.89.181.44"),
            point_to_point("wg0", "100.64.0.9"),
        ];
        assert_eq!(
            choose_tailscale_ip(&candidates).as_deref(),
            Some("100.89.181.44")
        );

        let macos_candidates = vec![
            iface("en0", "192.168.1.10"),
            point_to_point("wg0", "100.64.0.9"),
            point_to_point("utun3", "100.127.255.1"),
        ];
        assert_eq!(
            choose_tailscale_ip(&macos_candidates).as_deref(),
            Some("100.127.255.1")
        );

        // Outside 100.64.0.0/10 must not match
        let non_cgnat = vec![
            point_to_point("utun1", "100.63.255.254"),
            point_to_point("utun2", "100.128.0.1"),
            LanCandidate {
                is_up: false,
                ..point_to_point("tailscale0", "100.80.1.1")
            },
        ];
        assert_eq!(choose_tailscale_ip(&non_cgnat), None);
    }

    #[test]
    fn parses_manual_endpoints_and_builds_server_endpoint_list() {
        let https_default = parse_manual_endpoint("https://ear.example.com/path").unwrap();
        assert_eq!(https_default.kind, EndpointKind::Manual);
        assert_eq!(https_default.scheme, "https");
        assert_eq!(https_default.host, "ear.example.com");
        assert_eq!(https_default.port, 443);

        let http_custom = parse_manual_endpoint("http://100.88.1.2:32783").unwrap();
        assert_eq!(http_custom.scheme, "http");
        assert_eq!(http_custom.host, "100.88.1.2");
        assert_eq!(http_custom.port, 32783);

        let http_default = parse_manual_endpoint("http://my-mac.ts.net").unwrap();
        assert_eq!(http_default.port, 80);

        assert!(parse_manual_endpoint("ftp://example.com").is_none());
        assert!(parse_manual_endpoint("example.com:32783").is_none());
        assert!(parse_manual_endpoint("http://example.com:0").is_none());

        let endpoints = build_server_endpoints(
            "192.168.1.50",
            32783,
            Some("100.89.181.44"),
            Some("https://home.example.com:8443"),
        );
        assert_eq!(endpoints.len(), 3);
        assert_eq!(endpoints[0].kind, EndpointKind::Lan);
        assert_eq!(endpoints[0].host, "192.168.1.50");
        assert_eq!(endpoints[1].kind, EndpointKind::Tailscale);
        assert_eq!(endpoints[1].host, "100.89.181.44");
        assert_eq!(endpoints[2].kind, EndpointKind::Manual);
        assert_eq!(endpoints[2].scheme, "https");
        assert_eq!(endpoints[2].port, 8443);
    }
}
