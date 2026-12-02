// PROTOTYPE of the alpha pass. Not to be merged as it is: see ../../README.md.
// SPDX-License-Identifier: ISC

//! Which addresses the proxy may connect to (second audit, finding 15: "an
//! address that resolves to loopback, link-local, private or the host's own
//! range is refused").
//!
//! The classes are written out by hand, from the octets, so that the code
//! does not depend on which helper methods a given Rust release has. What is
//! NOT here: the host's own public addresses. Finding them needs
//! `getifaddrs(3)`, which the standard library does not offer.

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};

/// The verdict on one address. `Internal` carries the reason for the log.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AddrClass {
    Public,
    Internal(&'static str),
}

impl AddrClass {
    pub fn is_public(self) -> bool {
        self == AddrClass::Public
    }
}

pub fn classify(ip: IpAddr) -> AddrClass {
    match ip {
        IpAddr::V4(v4) => classify_v4(v4),
        IpAddr::V6(v6) => classify_v6(v6),
    }
}

pub fn classify_v4(ip: Ipv4Addr) -> AddrClass {
    let [a, b, c, _] = ip.octets();
    let reason = match (a, b, c) {
        (0, _, _) => "unspecified",                       // 0.0.0.0/8
        (10, _, _) => "private",                          // 10.0.0.0/8
        (100, 64..=127, _) => "cgnat",                    // 100.64.0.0/10
        (127, _, _) => "loopback",                        // 127.0.0.0/8
        (169, 254, _) => "link-local",                    // 169.254.0.0/16
        (172, 16..=31, _) => "private",                   // 172.16.0.0/12
        (192, 0, 0) => "protocol-assignments",            // 192.0.0.0/24
        (192, 0, 2) | (198, 51, 100) | (203, 0, 113) => "documentation",
        (192, 168, _) => "private",                       // 192.168.0.0/16
        (198, 18..=19, _) => "benchmarking",              // 198.18.0.0/15
        (224..=239, _, _) => "multicast",                 // 224.0.0.0/4
        (240..=255, _, _) => "reserved",                  // 240.0.0.0/4, broadcast
        _ => return AddrClass::Public,
    };
    AddrClass::Internal(reason)
}

pub fn classify_v6(ip: Ipv6Addr) -> AddrClass {
    let s = ip.segments();
    let embedded = |hi: u16, lo: u16| Ipv4Addr::new((hi >> 8) as u8, hi as u8, (lo >> 8) as u8, lo as u8);

    if s == [0, 0, 0, 0, 0, 0, 0, 0] {
        return AddrClass::Internal("unspecified");
    }
    if s == [0, 0, 0, 0, 0, 0, 0, 1] {
        return AddrClass::Internal("loopback");
    }
    // ::ffff:a.b.c.d reaches the IPv4 address a.b.c.d on systems that map.
    if s[..5] == [0, 0, 0, 0, 0] && s[5] == 0xffff {
        return classify_v4(embedded(s[6], s[7]));
    }
    // ::a.b.c.d, deprecated. Nothing public lives here.
    if s[..6] == [0, 0, 0, 0, 0, 0] {
        return AddrClass::Internal("v4-compatible");
    }
    // 64:ff9b::/96: a NAT64 gateway turns it into the embedded IPv4 address.
    if s[0] == 0x64 && s[1] == 0xff9b && s[2..6] == [0, 0, 0, 0] {
        return classify_v4(embedded(s[6], s[7]));
    }
    // 64:ff9b:1::/48: NAT64 for local use.
    if s[0] == 0x64 && s[1] == 0xff9b && s[2] == 1 {
        return AddrClass::Internal("nat64-local");
    }
    // 2002:AABB:CCDD::/48 is 6to4 for the IPv4 address AA.BB.CC.DD.
    if s[0] == 0x2002 {
        return match classify_v4(embedded(s[1], s[2])) {
            AddrClass::Public => AddrClass::Public,
            AddrClass::Internal(_) => AddrClass::Internal("6to4-internal"),
        };
    }
    if s[0] == 0x2001 && s[1] == 0 {
        return AddrClass::Internal("teredo"); // 2001::/32
    }
    if s[0] == 0x2001 && s[1] == 0x0db8 {
        return AddrClass::Internal("documentation"); // 2001:db8::/32
    }
    if s[0] & 0xfe00 == 0xfc00 {
        return AddrClass::Internal("private"); // fc00::/7
    }
    if s[0] & 0xffc0 == 0xfe80 {
        return AddrClass::Internal("link-local"); // fe80::/10
    }
    if s[0] & 0xffc0 == 0xfec0 {
        return AddrClass::Internal("site-local"); // fec0::/10, deprecated
    }
    if s[0] & 0xff00 == 0xff00 {
        return AddrClass::Internal("multicast"); // ff00::/8
    }
    // Everything that is handed out for public use is inside 2000::/3.
    if s[0] & 0xe000 != 0x2000 {
        return AddrClass::Internal("reserved");
    }
    AddrClass::Public
}

#[cfg(test)]
mod tests {
    use super::*;

    fn v4(text: &str) -> AddrClass {
        classify(IpAddr::V4(text.parse().unwrap()))
    }

    fn v6(text: &str) -> AddrClass {
        classify(IpAddr::V6(text.parse().unwrap()))
    }

    #[test]
    fn ipv4_classes() {
        for (text, reason) in [
            ("0.0.0.0", "unspecified"),
            ("0.1.2.3", "unspecified"),
            ("10.0.0.1", "private"),
            ("10.255.255.255", "private"),
            ("100.64.0.1", "cgnat"),
            ("100.127.255.255", "cgnat"),
            ("127.0.0.1", "loopback"),
            ("127.255.255.254", "loopback"),
            ("169.254.169.254", "link-local"),
            ("172.16.0.1", "private"),
            ("172.31.255.255", "private"),
            ("192.0.0.8", "protocol-assignments"),
            ("192.0.2.1", "documentation"),
            ("192.168.1.1", "private"),
            ("198.18.0.1", "benchmarking"),
            ("198.19.255.255", "benchmarking"),
            ("198.51.100.7", "documentation"),
            ("203.0.113.7", "documentation"),
            ("224.0.0.1", "multicast"),
            ("239.255.255.255", "multicast"),
            ("240.0.0.1", "reserved"),
            ("255.255.255.255", "reserved"),
        ] {
            assert_eq!(v4(text), AddrClass::Internal(reason), "{text}");
        }
        // The neighbours of each range are public.
        for text in [
            "1.1.1.1", "9.255.255.255", "11.0.0.0", "100.63.255.255", "100.128.0.0", "126.255.255.255",
            "128.0.0.1", "169.253.0.1", "169.255.0.1", "172.15.255.255", "172.32.0.0", "192.0.1.1",
            "192.0.3.1", "192.167.255.255", "192.169.0.0", "198.17.255.255", "198.20.0.0", "223.255.255.255",
            "8.8.8.8", "93.184.216.34",
        ] {
            assert_eq!(v4(text), AddrClass::Public, "{text}");
        }
    }

    #[test]
    fn ipv6_classes() {
        for (text, reason) in [
            ("::", "unspecified"),
            ("::1", "loopback"),
            ("::2", "v4-compatible"),
            ("::7f00:1", "v4-compatible"),
            ("fc00::1", "private"),
            ("fd12:3456:789a::1", "private"),
            ("fe80::1", "link-local"),
            ("febf::1", "link-local"),
            ("fec0::1", "site-local"),
            ("ff02::1", "multicast"),
            ("2001:db8::1", "documentation"),
            ("2001:0:4136:e378:8000:63bf:3fff:fdd2", "teredo"),
            ("64:ff9b:1::a00:1", "nat64-local"),
            ("100::1", "reserved"),
            ("4000::1", "reserved"),
            ("e000::1", "reserved"),
        ] {
            assert_eq!(v6(text), AddrClass::Internal(reason), "{text}");
        }
        for text in ["2606:4700:4700::1111", "2001:4860:4860::8888", "2a00:1450:4001:81b::200e", "3fff:ffff::1"] {
            assert_eq!(v6(text), AddrClass::Public, "{text}");
        }
    }

    #[test]
    fn ipv4_inside_ipv6() {
        // IPv4-mapped: the class of the IPv4 address inside.
        for (text, reason) in [
            ("::ffff:127.0.0.1", "loopback"),
            ("::ffff:10.0.0.1", "private"),
            ("::ffff:192.168.0.1", "private"),
            ("::ffff:172.16.0.1", "private"),
            ("::ffff:169.254.169.254", "link-local"),
            ("::ffff:100.64.0.1", "cgnat"),
            ("::ffff:0.0.0.0", "unspecified"),
            ("::ffff:224.0.0.1", "multicast"),
            ("::ffff:7f00:1", "loopback"),
        ] {
            assert_eq!(v6(text), AddrClass::Internal(reason), "{text}");
        }
        assert_eq!(v6("::ffff:8.8.8.8"), AddrClass::Public);
        // NAT64 and 6to4 carry an IPv4 address as well.
        assert_eq!(v6("64:ff9b::7f00:1"), AddrClass::Internal("loopback"));
        assert_eq!(v6("64:ff9b::a00:1"), AddrClass::Internal("private"));
        assert_eq!(v6("64:ff9b::808:808"), AddrClass::Public);
        assert_eq!(v6("2002:7f00:1::1"), AddrClass::Internal("6to4-internal"));
        assert_eq!(v6("2002:c0a8:101::1"), AddrClass::Internal("6to4-internal"));
        assert_eq!(v6("2002:808:808::1"), AddrClass::Public);
    }
}
