# TempleOS — Multi-Architecture Strategy

## Objective
Preserve the simplicity and direct hardware access of TempleOS while developing a portable core for desktop, embedded, tablet, and dedicated AI or cryptocurrency compute workloads.

## Architecture
- Shared core: memory allocation, scheduling, synchronization, filesystem and networking interfaces.
- Architecture-specific layer: boot, interrupts, exceptions, page tables, atomics, context switching and CPU initialization.
- Platform layer: firmware, timers, PCIe or SoC buses, DMA, storage and network drivers.
- Compute layer: accelerator discovery, memory transfers, command submission and workload runtimes.

TempleOS and Calico C are closely tied to x86-64. Porting requires a compiler backend or alternative bootstrap strategy as well as kernel changes. Preserve Classic as the reference implementation.

## Proposed editions
- Classic: traditional desktop and Calico C environment.
- Compute: minimal headless system for AI inference and mining experiments.
- Embedded: device-specific minimal builds.
- Mobile: ARM64 tablets, subject to bootloader and SoC driver availability.

## Roadmap
1. Stabilize physical x86-64 boot, NVMe, networking and SSH.
2. Inventory architecture dependencies and define portable interfaces.
3. Build a minimal headless x86-64 configuration.
4. Select one GPU and investigate documented interfaces, firmware and runtime requirements. CUDA and ROCm are not native TempleOS runtimes.
5. Benchmark throughput, latency, energy per workload and reliability against minimal Linux on identical hardware. Low OS overhead does not automatically improve GPU performance.
6. Prototype ARM64 under emulation, including compiler support, then target a documented physical platform. Consider RISC-V next.

## Development principles
Keep changes modular, preserve a working Classic baseline, and test each milestone independently. Avoid assuming that a single driver or boot implementation will work across architectures. Treat this as a proposed roadmap, not a claim of implemented functionality.
