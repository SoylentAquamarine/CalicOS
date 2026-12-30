# IPv4 networking upgrade plan

Status: approved by Steve, 29 December 2026, as roadmap item 15a. Phase 1 comes before the web browser. Phase 4 stays optional and for later. Not started.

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

- IPsec over IPv4: ESP, security policy and association databases, anti-replay, transport/tunnel modes, IKEv2 key management and NAT traversal. Use reviewed cryptographic implementations, secure randomness and test vectors; do not invent cryptographic algorithms.
- L2TP: evaluate L2TPv2 and PPP integration; L2TP alone does not encrypt, so use IPsec for protected links.
- PPTP: legacy interoperability only, isolated and disabled by default; obsolete authentication/encryption must not be represented as secure. Defer implementation unless a concrete need arises.
- Kerberos v5: optional authentication module, initially evaluate client interoperability, time synchronization, DNS, ticket storage and credential protection. Kerberos is authentication, not a replacement for IPsec.

## Verification and rollout

For each phase, add unit tests, independent packet captures and interoperability tests against Linux and, where useful, lwIP. Test malformed/overlapping fragments, loss, duplication, reordering, MTU changes, checksum errors, resource exhaustion, concurrent sessions and firewall behavior. Verify existing DHCP, DNS, ping and SSH regressions in VMs and on supported physical NICs. Use isolated networks until security gates pass. Record results, memory/CPU costs and known limitations; make each phase independently reviewable and reversible.

Priority: IPv4 correctness and bounded resources first, then advanced TCP, socket compatibility, and optional security protocols. No IPv6 work.
