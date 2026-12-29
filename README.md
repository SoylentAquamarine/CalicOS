# CalicOS

CalicOS is a self-hosting x86-64 operating system with a graphical desktop, a Calico C compiler and a network stack. It grew from TempleOS 5.03, released into the public domain by Terry A. Davis.

## Build

Run `tools/build.sh` from the repository root. It builds offline and boots the result in QEMU. The image is `build/calicos-<revision>.raw`. See [Building CalicOS](docs/BUILD.md) for dependencies and USB instructions.

## Repository

- [src/](src/) contains the operating system in [installed disk layout](docs/SOURCE-TREE.md).
- [bootstrap/](bootstrap/) supplies the initial kernel and compiler.
- [tools/](tools/) contains the build, UEFI loader, packer, [QEMU sweep](docs/QEMU-SWEEP.md) and machine utilities.
- [docs/](docs/) covers design and hardware tests. [ROADMAP.md](ROADMAP.md) tracks development.
- [legacy/](legacy/) preserves the retired build for reference.

## Machines

Development runs on the ThinkStation P310 with Arch Linux, as `steve` in `~/Projects/CalicOS`. Keep images in `~/images`. The [HP](tools/hp/) and [MacBook Pro](tools/mac/) are hardware test machines.
