# 09 Networking stack
**Scope:** IPv4/IPv6, TCP/UDP, ICMP, fragmentation, routing domains, sockets, IPsec.
**Upstream:** OpenBSD sys/netinet*.
**Lessons:** fragment bookkeeping bugs (18f61d6159; 435e5e6ea1 corrected drop statistics), per-rdomain reassembly (a06b8c1337), bounded handshake buffering (8a942bf3b7), udp_output overflow (5e59bc2ab7), mbuf init (fa937058ef).
**Decisions:** hard caps on all reassembly/queue state; randomized IDs/ports/ISNs; no source routing; IPv6 RA/ND guarded by default; no promiscuous capture without human-presence; bpf restricted.
**Tests:** packet fuzzers, scapy/frag torture, netns-style (rdomain) isolation tests.

**Waiting for this plan's network design (decisions GJ and GS):** how names are looked up on the host and in cells (`/etc/resolv.conf` stays unchecked until then, GJ), and what the gate `check-listening.sh` does about a DHCP client, whose socket on udp port 68 it names as a failure today (GS, 2026-12-12: decided with this plan; the gate stays strict until then). Options kept for GS: an exception for that socket on the interfaces whose `hostname.if` asks for `inet autoconf`; static addresses only, which a laptop moved between networks cannot live with. Seen on 2026-12-12 under QEMU: with `inet autoconf` the interface gets its address, the firewall rules are OpenBSD's default, and the gate fails, naming that socket.
