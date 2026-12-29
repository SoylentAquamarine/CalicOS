# Security tests

Penetration tests of CalicOS from the ThinkStation (Arch). Tools installed there on 29 Dec 2026:
nmap, tcpdump, tshark (wireshark-cli), scapy, netcat (openbsd), hping3, ssh-audit.
Keep tests confined to the designated CalicOS target. Leave other machines and their firewalls alone.

## 29 December 2026, MacBook Pro (10.0.0.241), CalicOS 0.1.0

| Test | Result |
|---|---|
| All 65535 TCP ports (`nmap -sS -p- --max-rate 200`) | Only 22 (SSH) open; every other port dropped, no answer |
| Top 100 UDP ports (`nmap -sU`) | No answer on any |
| Ping from the network | Dropped (by design: no rule lets strangers in) |
| `ssh-audit` | Key exchange curve25519-sha256, host key ssh-ed25519, cipher chacha20-poly1305, strict key exchange (Terrapin fix). Warnings only: no post-quantum key exchange; hmac-sha2-256 is listed but never used with chacha20-poly1305 |
| SSH with a password | Refused: only public keys are offered |
| SSH with an unknown key | Refused |
| Machine during and after the scans | Kept running; SSH answered at once afterwards |

The firewall (FwRep) counted 131231 packets stopped and 0 outgoing packets stopped.

## Hardening still to do

- [ ] Post-quantum key exchange for SSH (mlkem768x25519-sha256), so recorded traffic stays safe later.
- [ ] Limit SSH login attempts per address (slow down guessing; keys make guessing hopeless, but it saves work).
- [ ] Malformed-packet tests with scapy (bad lengths, fragments, TCP flag mixes) against the network stack, in QEMU first, then the HP with the watchdog armed.
- [ ] SSH protocol fuzzing (bad packet lengths, wrong message order), in QEMU first.
- [ ] Repeat on the HP when it is back up.
