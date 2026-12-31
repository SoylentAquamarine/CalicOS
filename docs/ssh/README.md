# SSH server

Log in to CalicOS from another computer on the home network with a normal `ssh` client. Added on 26 December 2026 at Steve's request, so that Claude can work on the live machine.

```
ssh templeos 'DrvRep;'          # run Calico C, get its output back, exit code 1 on error
ssh templeos                    # a prompt: each line is Calico C. Ctrl-D leaves.
```

Each line is compiled and run in the SSH task, with full control of the machine, like a terminal at the keyboard. Variables last until you log out.

## How it is protected

- **Home network only.** TCP accepts calls only on the SSH port, and only from the same network as CalicOS (same address and mask). The fence (`src/System/Network/Net.HC`) keeps everything past the router out.
- **Keys only.** No passwords exist. Only the public keys in `Keys.HC` can log in. A wrong key is refused, and 10 failed tries end the connection.
- **Modern methods, one of each:** `curve25519-sha256` to agree keys, `ssh-ed25519` for the machine and for logging in, `chacha20-poly1305@openssh.com` to scramble and seal every packet. OpenSSH's strict key exchange (against the Terrapin attack) is used when the client supports it.
- **One connection at a time.** At most 2 half-open calls (TCP).

## Keys

`tools/ssh-keys.py` makes, once, and keeps outside the repository:

| File | What |
|---|---|
| `~/.ssh/id_ed25519_templeos` | This PC's key for logging in |
| `~/images/keys/calicos_host` | CalicOS's own key, so `ssh` can tell it is really CalicOS |
| `~/images/keys/authorized.pub` | Optional: more public keys allowed in, one per line |

It writes `ssh/Keys.HC` (git-ignored, **secret**), which only a `KEYS=1` build copies into the image, and adds `templeos` and `templeos-qemu` to `~/.ssh/config` and `known_hosts`. Run `python tools/ssh-keys.py --ip 10.0.0.X` once the HP's address is known. Anyone with the stick or the image file has the host key, so keep both private.

## Files

| File | What |
|---|---|
| `Crypto.HC` | SHA-256, SHA-512, X25519, Ed25519 (after TweetNaCl, public domain), ChaCha20, Poly1305 |
| `SshPkt.HC` | Packets: packing, sealing and checking them. The server and the client both use it |
| `Ssh.HC` | The server: key exchange, login, one session channel, running Calico C |
| `MakeSsh.HC` | Loads Keys, Crypto and Ssh into Adam. `src/System/StartUp/NetBoot.HC` runs it and starts the server after the network is up |
| `SshOut.HC`, `SshTerm.HC`, `MakeSshOut.HC` | The client, to work on another computer: see [CLIENT.md](CLIENT.md) |
| `CryptoTest.HC` | Fixed inputs, results as hex. `tools/ssh-vectors.py` checks them against Python's `cryptography` |

## Tested (26 December 2026, QEMU)

- All 20 crypto results match Python's `cryptography`. X25519 takes 16 ms, an Ed25519 signature 50 ms.
- OpenSSH 10.3 logs in with the key and runs commands. Checked: a key that isn't allowed is refused, plus exceptions, compiler errors, 3000 lines of output and an interactive session.
- `tools/ssh-kex-check.py` replays the key exchange in Python and says which value differs. It found the one bug so far.

For a local SSH test use a private keyed build and the QEMU sweep with an e1000 card. Connect with `ssh -p 2240 templeos-qemu`.

## Calico C traps found on the way

- `reg` is a keyword. Naming a parameter `reg` broke the whole drivers file, and with it the network.
- There is no `continue`, and a label can't come straight before `}`.
- `*(buf(U64 *)+i)=x` wrote somewhere else entirely. Use a plain byte loop.
- In `.HC` files, `$` starts a DolDoc command. Write `$$` for a dollar sign, also in `'$$'`.
- `(F64 value)(I64)` reinterprets the bits. Use `ToI64()` to convert.
- Exceptions and compiler errors wait for the Adam task. A script that keeps Adam busy makes every `throw` hang.

## Not done

- Changing keys during a session (OpenSSH asks after about 1 GB). The server hangs up instead. Connect again.
- File copying (`scp`/`sftp`). Instead: `tools/calicos-put.sh LOCAL C:/Home/Name.HC` sends one file in hex pieces, checks its SHA-256 on CalicOS and only then puts it in place (the old one becomes `.old`).
- A command that never ends blocks SSH until CalicOS restarts.
