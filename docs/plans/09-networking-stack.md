# 09 Networking stack
**Scope:** IPv4/IPv6, TCP/UDP, ICMP, fragmentation, routing domains, sockets, IPsec.
**Upstream:** OpenBSD sys/netinet*.
**Lessons:** fragment bookkeeping bugs (18f61d6159; 435e5e6ea1 corrected drop statistics), per-rdomain reassembly (a06b8c1337), bounded handshake buffering (8a942bf3b7), udp_output overflow (5e59bc2ab7), mbuf init (fa937058ef).
**Decisions:** hard caps on all reassembly/queue state; randomized IDs/ports/ISNs; no source routing; IPv6 RA/ND guarded by default; no promiscuous capture without human-presence; bpf restricted.
**Tests:** packet fuzzers, scapy/frag torture, netns-style (rdomain) isolation tests.
