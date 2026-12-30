# IPv4 networking upgrade plan

Status: approved by Steve, 29 December 2026, as roadmap item 15a. Phase 1 comes before the web browser. Phase 4 stays optional and for later, except WireGuard, which Steve moved forward on 30 December 2026 (roadmap item 15b). Not started.

## Goals and scope

Keep the native Calico C networking stack small, understandable, secure and configurable. IPv4 only; IPv6 is explicitly out of scope. Use BSD-licensed lwIP as a reference for capabilities and interoperability, not as an automatic replacement. Record provenance and preserve required notices for any borrowed code.

## Baseline

See [network guide](network/README.md), [TCP source](../src/System/Network/NetTCP.HC), and [third-party policy](../THIRD-PARTY.md). The existing stack supports Ethernet, ARP, IPv4, ICMP, DHCP, DNS, UDP and TCP, including restricted incoming SSH connections. It rejects IPv4 fragments, has four TCP connection slots and four UDP conversation slots, and omits window scaling and selective acknowledgments. Existing test results are useful but not an independent security audit.

## Phase 1 — IPv4 correctness and resource control

- Implement bounded IPv4 fragment reassembly (RFC 791, 1122): key by source, destination, protocol and identification; validate lengths, offsets and alignment; reject ambiguous overlaps; expire incomplete datagrams; cap per-source and global memory and fragment counts. Deliver only complete validated datagrams. Handle outbound fragmentation where required and support path MTU discovery (RFC 1191), including validated ICMP errors.
- Review UDP length and checksum handling, datagram boundaries, binding, receive queues and ICMP errors. Preserve DHCP and DNS behavior.
- Replace hard-coded TCP/UDP slot counts with administrator-configurable limits, retaining four as the initial TCP default unless measurements justify a change. Separate limits for active connections, listeners, pending handshakes and UDP endpoints. Bound memory globally and per endpoint; report resource use and reject excess requests cleanly. Allocate on demand where practical.
- Keep the default-deny firewall (`Fw.HC`), which replaced the temporary fence on 27 December 2026. Review scheduling, synchronization and ownership of buffers as kernel isolation evolves.

## Phase 2 — TCP improvements

- Retain existing sliding-window flow control and improve it with negotiated window scaling (RFC 7323), selective acknowledgments (RFC 2018/6675), and optional timestamps after review.
- Audit retransmission timers, congestion control, connection state transitions, TIME-WAIT, resets, zero-window probes and MSS handling against RFC 9293, 6298 and 5681. Document deliberate deviations.
- Generalize incoming listeners and backlog handling subject to firewall policy and configured limits. Avoid unbounded allocation during handshake floods.
- Measure memory per connection, throughput, latency, loss recovery and fairness before changing defaults.

## Phase 3 — Application compatibility

Add a native Calico C BSD-style socket interface over the existing stack: socket, bind, listen, accept, connect, send/recv, sendto/recvfrom, shutdown, close, socket options and readiness/timeouts. Define error semantics, blocking/nonblocking behavior and task ownership. Keep existing native APIs working. This is a compatibility interface, not a requirement to import BSD code.

## Phase 4 — Optional security and tunneling (future)

Design extension points now; implement separately only after the core is stable. All modules disabled by default, with explicit administrator activation and firewall rules.

- **WireGuard:** the VPN to build first, see [below](#wireguard). The rest of this list is only for a network that can't use it.
- IPsec over IPv4: ESP, security policy and association databases, anti-replay, transport/tunnel modes, IKEv2 key management and NAT traversal. Use reviewed cryptographic implementations, secure randomness and test vectors; do not invent cryptographic algorithms.
- L2TP: evaluate L2TPv2 and PPP integration; L2TP alone does not encrypt, so use IPsec for protected links.
- PPTP: legacy interoperability only, isolated and disabled by default; obsolete authentication/encryption must not be represented as secure. Defer implementation unless a concrete need arises.
- Kerberos v5: optional authentication module, initially evaluate client interoperability, time synchronization, DNS, ticket storage and credential protection. Kerberos is authentication, not a replacement for IPsec.

## WireGuard

Roadmap item 15b. A small, modern VPN protocol, built into Linux. [How it works](https://www.wireguard.com/protocol/). Written in Calico C from the protocol's description, checked against a real Linux WireGuard. First as the side that connects out, to a home server or a VPN company. Accepting connections comes later, if it is wanted.

**What we have.** `System/Network/Ssh/Crypto.HC` has X25519, ChaCha20 and Poly1305. WireGuard puts the last two together in its standard form (RFC 8439), which is not quite how SSH uses them. Missing: BLAKE2s, and later XChaCha20 for the server's anti-flood reply.

**The clock.** It doesn't have to be exact, but it must never go backwards: the other side refuses a start message that is older than the last one it saw. And a clock pushed far ahead locks us out once it is right again ([known limitations](https://www.wireguard.com/known-limitations/)). The time servers we use don't prove who they are, so:

- keep the last time used on disk, and never send an older one
- a big jump from the time server is not simply believed: ask a second server first

**Steps**

1. [ ] Move the shared encryption out of the SSH folder, so SSH, WireGuard and TLS use one copy. Add BLAKE2s. Test each with the published test values
2. [ ] Random numbers good enough for keys, or it refuses to start (`NetRand.HC`)
3. [ ] The handshake, tested against Linux in a VM
4. [ ] The tunnel as a second network connection. Today there is one card and one gateway, so the network code must learn to choose. Smaller packets (1420 bytes) inside
5. [ ] The firewall covers the tunnel as well: nothing gets in through it that isn't allowed. A choice to block everything when the VPN is down
6. [ ] DNS through the tunnel, so names don't leak outside it
7. [ ] A Control Panel page: on and off, load a standard WireGuard settings file, state, last contact
8. [ ] The private key is readable only by the system, never shown and never in the log. It needs the file locks from ring 3 and accounts (13); until then only for testing
9. [ ] Attack it: damaged, repeated and forged packets, floods, lost network

## Verification and rollout

For each phase, add unit tests, independent packet captures and interoperability tests against Linux and, where useful, lwIP. Test malformed/overlapping fragments, loss, duplication, reordering, MTU changes, checksum errors, resource exhaustion, concurrent sessions and firewall behavior. Verify existing DHCP, DNS, ping and SSH regressions in VMs and on supported physical NICs. Use isolated networks until security gates pass. Record results, memory/CPU costs and known limitations; make each phase independently reviewable and reversible.

Priority: IPv4 correctness and bounded resources first, then advanced TCP, socket compatibility, and optional security protocols. No IPv6 work.
