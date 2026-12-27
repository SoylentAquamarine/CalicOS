# CalicOS — origin and credits

**CalicOS V0.1.0 is based on TempleOS V5.03 by Terry A. Davis.**

Terry A. Davis wrote TempleOS, alone, from 2003 to 2017: kernel, compiler, language (HolyC), file system, graphics and boot loaders. He released it into the **public domain**. The system itself says so (`Doc/Features.DD`: "Free, public domain, 100% open source"; `Doc/Charter.DD`; `Doc/FAQ.DD`, "How come it is public domain, not GPL?"). Public domain means anyone may use, change and redistribute it, under any name, without permission or conditions.

CalicOS keeps his credit all the same: in the About box, on the kernel's first line, and here.

## What CalicOS started from

- Source: [cia-foundation/TempleOS](https://github.com/cia-foundation/TempleOS), commit `c26482bb6ad3f80106d28504ec5db3c6a360732c`, the final release, V5.03.
- The original is kept unchanged as a reference in the separate TempleOS Classic repository. This repository holds the changes and the build (`tools/build-image.sh`), which applies them to that source.

## What CalicOS changes

- **Hardware:** UEFI boot loader; NVMe, SATA (AHCI) and USB 1.1/2.0/3.0 drivers; more network cards; multicore on modern PCs; large screens.
- **Additions:** network stack and SSH; desktop and settings.
- **Removed:** the random word, passage, song and doodle features and the Bible ([docs/TERMS_AUDIT.md](docs/TERMS_AUDIT.md)).
- **Kept as Terry made it:** ring 0, one address space, 640x480 in 16 colours, HolyC.

## Other credits

- `Kernel/FontStd.HC`, the system font, comes from FreeDOS and is public domain, as `Doc/Credits.DD` says.
- The CalicOS logo and the calico cats pictures in `branding/` were made for this project.

## Not affiliated

CalicOS is an independent project. It is not made, endorsed or supported by Terry A. Davis, his family, or the maintainers of any TempleOS archive. "TempleOS" is used only to say where CalicOS comes from.

## Licence of the CalicOS additions

Not decided yet. Until it is, the original TempleOS parts stay public domain, and the new code has no licence statement.
