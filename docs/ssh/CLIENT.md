# SSH client

Work on another computer from CalicOS: a terminal there, one command, or copying a file. SSH is the usual way to log in to a Linux computer over the network. Everything that is sent is scrambled, so that nobody in between can read or change it.

## How to use it

**1. Make your key, once.** Type in a terminal:

```
SshMyKey;
```

It asks, makes a key and shows one line that starts with `ssh-ed25519`. This line is public. Put it on the other computer, as one line in the file `.ssh/authorized_keys` of your user there. Later, `SshMyKey;` shows the same line again.

You can also log in with a password first, if the other computer allows that, and put the line there yourself. Without a key of your own the client asks for the password. (Not on a computer with a poor random generator: see below.)

**2. Connect.**

```
Ssh("user@address");               // a terminal there, in this window
Ssh("user@address",TRUE);          // the same on the whole screen, without a frame
SshRun("user@address","ls");       // one command: shows its answer, returns its exit code
SshGet("user@address","there.txt","C:/Home/Here.TXT");    // copy a file from there
SshPut("user@address","C:/Home/Here.TXT","there.txt");    // copy a file to there
```

The address is a name or four numbers. Write `user@address:2222` for another port than 22. A name of a file there that doesn't start with `/` begins in your own folder there.

The first time, CalicOS shows the other computer's key and asks whether it is the right one. Compare it with what this command shows on that computer: `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`.

**In the terminal:** `exit` or Ctrl-D ends it. If the program there ended with a code other than 0, or by a signal, that is shown. Ctrl-Alt-C hangs up, also when the other side doesn't answer any more. If nothing is heard from the other computer for 15 seconds, CalicOS asks whether it is still there. After a little more than a minute without any answer the connection ends. A command that is only quiet goes on. Shift-PageUp and Shift-PageDown look back at up to 1000 lines that scrolled away. Shift-Insert pastes the clipboard, as in the editor. Programs that ask for it are told where the pasted text begins and ends, so that a shell doesn't run it line by line. In other programs each line of it counts as typed, with Enter. When the window changes its size, the other side is told. Tall letters (8 x 16 dots) or small ones (8 x 8) follow the setting of your window. Small letters give more lines.

**If the other computer's key has changed**, CalicOS refuses to connect and shows both keys. If you know why (it was set up again), type `SshForget("address");` and connect again. If you don't know why, don't connect: somebody could be in between.

## What is protected, and how

- **One method for each job, the same as the server's:** `curve25519-sha256`, `ssh-ed25519`, `chacha20-poly1305@openssh.com`. A computer that offers anything else only is refused. The strict key exchange (it stops the Terrapin attack, where somebody in between removes packets) is a must. OpenSSH has it since version 9.6. **Older ones are refused.**
- **The other computer's key** is kept in `C:/etc/ssh/KnownHosts.TXT`, written as OpenSSH writes it. Your user name and your key are not sent before it was checked.
- **Your secret key** is in `C:/etc/ssh/UserKey.TXT`. It is never sent or shown. Programs in ring 3 (the part of the processor for programs that aren't trusted) can't open that folder. The file isn't locked with a password: whoever has the disk, or runs a program with full rights, can read it.
- **A password** is asked for only if your key isn't accepted and the other side allows passwords. It isn't shown while you type, not kept and not logged.
- **The firewall** gets one rule, for this one address and port. The rule goes when the connection ends, also when the window is closed or you press Ctrl-Alt-C. The other side is told first, so that its programs end too. Nothing is opened for calls from outside.
- **What the other side sends** is not trusted. Lengths, counts and sizes are checked. Text is shown as text: a `$` can't start a document command, and nothing that is sent is run. Titles, the clipboard and similar requests of programs there are ignored. A file that `SshGet` copies is kept as it is: if it holds document commands or links, the editor shows them as such, as in any other file. Look before you click a link in it.
- **Processors without a random generator of their own** (such as the MacBook's): making a key asks you to type about 60 letters, because the exact moments of typing can't be guessed. Without a key such a computer doesn't connect at all, also not with a password. The secrets of each connection are mixed with your key, so that they can't be guessed either.

## Limits

- 16 MB for one file. `SshGet` keeps the whole file in memory before it writes it. `SshPut` writes a second file beside the old one (`NAME.calicos-` and six letters, made with `mktemp`). When all of it has arrived, it takes the old one's place in one step and with the same permissions (not the special ones such as setuid, which Linux removes when a file is written). Until then the old one stays as it was. So there must be room for both, and you must be allowed to make files in that folder. Other names of the same file (hard links) keep the old contents. If the connection or the program there ends at the very end, or you press Ctrl-Alt-C then, `SshPut` says that it isn't certain which of the two is there. If the other computer itself stops, the second file may stay behind.
- `SshRun` stops after 4 MB of answer. It sends no input to the command.
- 16 colours. Others become the nearest one. Bold letters are shown brighter.
- Letters that our font doesn't have become a similar one or a filled box. Chinese, Japanese and emoji can't be read.
- No mouse in programs there, no forwarding of ports, no key agent, no SFTP, no jump over a third computer.
- 4 connections of any kind fit at once in CalicOS's network, and the server uses the same places.
- While an update is being fetched, the client refuses to connect, because both change the firewall's list.

## Files

| File | What |
|---|---|
| `src/System/Network/Ssh/SshOut.HC` | The client: connection, keys, login, commands, copying, the terminal's window |
| `src/System/Network/Ssh/SshTerm.HC` | The screen (VT100/xterm): reads escape sequences, draws, turns keys into bytes |
| `src/System/Network/Ssh/SshPkt.HC` | Packets, shared with the server |
| `src/System/Network/Ssh/MakeSshOut.HC` | Loads them. `src/System/StartUp/NetBoot.HC` runs it at the start |
| `tools/tests/ssh_client_vm.py` | The test in QEMU |
| `tools/tests/ssh_bad_server.py` | A server that breaks the rules on purpose |
| `tools/tests/ssh_guest.py` | Starts CalicOS in QEMU and gives it orders |

## Tested (31 December 2026, only in QEMU)

`python3 -B tools/tests/ssh_client_vm.py IMAGE` starts an OpenSSH 10 of its own on this computer's loopback address, with keys made for the test, and a second server that breaks the rules. All parts take about 15 minutes, because some really wait for a silent network. `--only put,use` runs only these parts. All of this passed:

- **Connection:** making a key (OpenSSH reads it and shows the same fingerprint), the first visit with no and yes, a refused key, a changed host key, a damaged list of known computers, wrong addresses. New keys in the middle of a connection, with OpenSSH every 200 KB. Ctrl-Alt-C, a closed window and `FwLoad;` in between: the firewall's rule was gone each time. A processor without a random generator (an emulated one).
- **39 broken answers**, each refused with a reason: lengths of 4 GB, damaged lists, a packet slipped in before the keys (Terrapin), a known host key without its secret half, a damaged seal, data without end, for another channel or past the allowed room, a channel to us, empty messages instead of an answer. A server that goes silent is given up after 30 seconds. Text with document commands in it was shown and not run.
- **What is left behind** when a connection ends at a bad moment: Ctrl-Alt-C or a stopped task while calling, a name server that doesn't answer. A terminal where nobody types for 45 seconds while OpenSSH wants new keys every 10, and one where a single sign of life is asked for.
- **Password** login with the test's own server only. Not with OpenSSH.
- **Copying:** 700 KB each way, with a quote, a space and a `$` in the name; empty and missing files; wrong sizes; permissions of a replaced file. What can go wrong there while a file is replaced: no room, a step that fails, a folder of that name made meanwhile, a file that may be written but not read, two copies at once, a connection that goes at the last step. Files that are too large, also packed ones, aren't read.
- **A silent network:** the other side says nothing more (ended after 75 seconds), the cable is out or the network card takes nothing (TCP gives up after 100 seconds). A command that is quiet for 100 seconds isn't touched.
- **Keys and clipboard:** 5000 keys at once, 50,000 pasted letters, 300,000 questions of a program to the screen: nothing lost, nothing mixed.
- **Terminal:** bash, less, top, htop, vim, tmux, a program with curses, another window size, looking back. 12 random mixes of 900 commands gave the same screen as tmux. Where tmux and xterm differ, we follow xterm, checked against written answers (there was no xterm here to compare with). 676 KB of nonsense did no harm.
- **Claude Code:** its first screen (choosing the colours) was drawn correctly. Nothing further was tried.

`python3 -B tools/tests/ssh_server_vm.py IMAGE` tests CalicOS's own server, because both share `SshPkt.HC`.

## Not tested

- A real computer: neither the HP nor the MacBook, no real network card, no real distance.
- nano (it isn't installed on the computer the tests ran on), working in Claude Code itself, sessions of hours.
- SSH servers other than OpenSSH.
- Two connections at the same time from two windows.
- A name for a file there that starts with `-`.
- Copying to a computer without GNU's `mv` and `stat` (a Mac, for example). Only a `mv` that refuses GNU's option was imitated.
- A second reader checked the code for security on 31 December 2026 and repaired what was found. That was no check by a specialist from outside, and the arithmetic (`Crypto.HC`) was only read, not proved.
