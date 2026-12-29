# Architecture separation and ARM64 roadmap

## Goal
Maintain one CalicOS source tree with a shared hardware-independent core and replaceable architecture and platform implementations. Preserve the working x86-64 system throughout. Native implementation remains Calico C wherever practical, with minimal architecture-specific assembly. No external machine required for normal OS operation.

## Phase 1: Audit
Inventory compiler instruction emission, inline assembly, CPU intrinsics, boot, interrupts, exception handling, context switching, page tables, atomics, timers, I/O ports, DMA, PCI and device assumptions. Classify each dependency as portable, CPU-specific, platform-specific or driver-specific. Record existing behavior and regression tests before moving code.

## Phase 2: Define boundaries
Proposed logical layout (adapt to existing repository conventions):
- core/: scheduler policy, allocation policy, filesystems, networking, UI, applications.
- arch/x86_64/ and arch/arm64/: CPU primitives, exception entry, context switching, MMU, atomics and instruction-specific code.
- compiler/: shared front end and separate x86-64 and AArch64 code generation, assembler and ABI support.
- platform/: firmware, board discovery, interrupt controllers, timers and buses.
- drivers/: reusable device drivers with explicit bus, DMA and interrupt interfaces.

Define contracts for virtual memory, task contexts, interrupt routing, synchronization, time, MMIO, DMA and boot handoff. Avoid x86-specific assumptions in shared interfaces. Specify memory ordering, alignment, endianness, calling conventions and executable relocation. Separate CPU architecture from board and device support.

## Phase 3: Refactor x86-64 first
Move one subsystem at a time behind the contracts; preserve current behavior and performance. Build and boot after each change. Validate existing BIOS/UEFI, storage, networking, graphics, multitasking and application compatibility on VMs and supported hardware. Do not start a wholesale rewrite or maintain a divergent OS fork.

## Phase 4: ARM64 bring-up
Implement AArch64 compiler backend and assembler, ABI, boot entry, exception vectors, page tables, interrupt controller, generic timer, atomics and context switching. Start on a documented virtual ARM64 platform, then select one physical board. Use firmware/device-tree or ACPI discovery as appropriate. Bring up serial console, memory, tasks, storage and networking before desktop and mobile-specific hardware. Address instruction cache synchronization for generated code.

## Phase 5: Shared ecosystem
Build architecture-independent modules from the same source, including planned Python, SQLite and networking components. Keep native binaries architecture-specific. Extend live image generation to separate architecture targets. Add cross-architecture regression tests, compiler differential tests and performance/footprint measurements.

## Gates
Each phase must retain a bootable x86-64 baseline. ARM64 acceptance requires native Calico C compilation and execution, memory and task isolation tests, reliable boot and storage, and shared application tests. Phone/tablet support is a separate hardware enablement effort, not implied by ARM64 support.

Status: proposed roadmap. Exact code boundaries require a source audit; no refactoring or ARM64 implementation is claimed.
