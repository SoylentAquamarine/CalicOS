# Sharing between computers: first design

Comes after accounts, because sharing needs people to share with. How two computers find, trust and talk to each other comes first, as [its own item](PARTNERS.md) (16c, Steve, 31 December 2026).

Asked for by Steve on 28 December 2026. Nothing here is built. He asked for a sound way to reach the goal: add another computer by its address, know each other's users, and reach each other's shared files in a limited way.

In the Control Panel this is **Networking**. The network card, addresses and name servers are a separate applet, **Network adapter**.

## Merge the names, not the passwords

If two computers copied each other's whole user list, one broken-into computer would give away the passwords of all of them. Two people called Steve on two machines would also become one by accident.

So each computer keeps its own users and passwords. What they exchange is:

- **who** the other computer is
- **which people** it has: name and picture only
- **a public key for each person**, which proves who they are without a password

It feels merged, because you see everyone in one list. But a password never leaves the computer it belongs to.

## Trusted computers

Steve, 28 December 2026: computers ignore each other unless they are in the group, and there are levels of trust. Standard words, no cat names.

| Level | Means | It can |
|---|---|---|
| **Not trusted** | Every computer we haven't added | Nothing. It gets no answer at all, not even "no" |
| **Read only** | Added | Be seen in Networking, and open files in folders shared with it |
| **Read and write** | Added, and trusted more | Also change files, where a share allows it |

- A new computer starts as Read only. Moving up is a choice, made on this computer
- Each side decides for itself. The HP can trust the MacBook more than the MacBook trusts the HP
- No level gives full control or opens the command line. That stays with the SSH key that Claude Code uses
- Trust isn't passed on. If A trusts B, and B trusts C, then A still doesn't trust C

## Trusting a computer, and trusting a person

They are two different questions, and both must say yes.

| | The computer | The person |
|---|---|---|
| Question | Is this really the MacBook, and how far do I trust it? | Is this really Steve, and what may he open? |
| Proved by | The computer's own key | The person's own key, unlocked when they log in there |
| Decides | The **most** that anyone on it can do | Which folders, and read or write |

**The smaller of the two wins.** On a Read only computer, Steve can only read, even in a folder he may change from a Read and write one.

- A computer's word is never enough. "This is Steve" counts only with Steve's own key. So a computer that has been broken into can't pretend to be people who aren't logged in there
- What it can still do is misuse the person who **is** logged in there. That is why the computer's level is the limit
- If a computer is lost or stolen, remove it. Its key and the people's keys that were on it stop working everywhere you do this

## Adding a computer

1. Networking, **Add computer**, type its address, such as 10.0.0.173
2. Both screens show the same short code. Someone says yes **on both**. This stops a stranger, or a computer in the middle, from joining in
3. Each stores the other's public key. From then on the key says who it is. The address is only where to look, because addresses change
4. It starts as Read only. Each shows the other's people. You choose who is who: "Steve on the HP is me"
5. Remove a computer with one click, and it is locked out at once

[Syncthing](https://docs.syncthing.net/dev/device-ids.html) works in much the same way: each device has a key, and both sides must add the other.

## Sharing a folder

Right-click a folder, **Share**:

| Choice | Options |
|---|---|
| With whom | Chosen people on chosen computers. Never "everyone" |
| What they may do | **Read** (normal), or **read and write** |
| Until | Always, or a date |

- **Nothing is shared at the start.** Adding a computer shares no files
- Each person gets a `Shared` folder. It is the easy place to put things
- Only that folder and what is in it can be reached. `C:/System`, `C:/etc`, Config folders and keys can never be shared
- A person's private vault is locked while they are logged out, so shared folders are kept outside it. The Share window says so
- Deleted and overwritten files go to a recycle folder first
- A log shows who opened and changed what
- Guests can't share or reach shares

Other computers appear in the file window under **Network**, with their shares as folders.

## How it travels: SFTP over SSH

We don't invent our own. [SFTP](https://datatracker.ietf.org/doc/html/draft-ietf-secsh-filexfer-02), version 3, is the file part of SSH. It is encrypted, and Linux, macOS and Windows have programs for it, so those can use the shares too. Our SSH server already has the encryption and the keys.

What is missing:

- [ ] SFTP in our SSH server
- [ ] The SSH client, also needed for "SSH out" in the roadmap. It is built here first if this comes earlier
- [ ] More than one connection at a time
- [ ] **A separate, limited kind of login.** Today every key that gets in has full control of the machine. A sharing key must only reach shared folders. It can never run a command

The sharing service checks every path itself, after working out where it really leads, so `..` and similar tricks get nowhere. That protects the files from the other computer even before ring 3 is finished. Programs already running on the same computer are another matter, and need ring 3.

## Order

1. [ ] SFTP, read only, one shared folder, between the HP and the MacBook
2. [ ] Trusted computers: pairing with the code on both screens, and ignoring every other computer
3. [ ] The Networking applet and the Share window
4. [ ] People: who is who, and choosing them for each share. The levels, and the rule that the smaller trust wins
5. [ ] Read and write, recycle folder, log
6. [ ] The Network place in the file window
7. [ ] **A security review and attack tests before it is switched on** outside a test VM: wrong keys, odd paths, broken messages, a paired computer that turns hostile

## Not now

- One password that works on every computer, and logging in to one from another
- Keeping folders the same on both sides (sync)
- Sharing over the internet. Home network only, and the firewall opens it only for paired computers
- Windows file sharing (SMB). Large, with a long history of holes
