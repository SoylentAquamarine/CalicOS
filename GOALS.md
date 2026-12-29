# TempleOS Lab — Engineering Goals

## Philosophy
Build on Terry A. Davis's elegant, compact and direct approach to operating-system design. Preserve simplicity, readability, performance and direct hardware access wherever compatible with safety. The original is a reference, not a restriction: substantial changes are welcome when justified. Keep the Classic reference repository untouched.

## Architecture
- Maintain one coherent shared core, separating CPU architecture, firmware/platform boot, and device-specific drivers through small explicit interfaces.
- Keep dependencies, abstractions, memory footprint and boot overhead minimal. Avoid duplicate implementations and speculative complexity.
- Preserve Calico C and existing strengths where practical; document intentional departures. Do not assume x86 assembly or compiler code is portable to ARM64.
- Follow the existing upstream-source and build-time patch workflow.

## Hardware targets
- Continue x86-64 PC support, including UEFI, NVMe, PCI discovery, networking, graphics and sound.
- Test the circa-2012 Intel MacBook Pro by USB first; isolate Apple EFI and hardware quirks from generic PC code.
- Prioritize Wi-Fi, starting with identified chipsets and documented firmware interfaces.
- Develop a minimal x86-64 AI compute profile targeting the incoming NVIDIA RTX 30-series GPU (exact model pending). Keep desktop components optional; prioritize PCIe, DMA, memory management, GPU compute and remote administration. CUDA compatibility is an unresolved engineering challenge; benchmark actual workloads rather than assuming a smaller OS improves GPU throughput.
- Investigate ARM64 ports for the Samsung phone (possibly Galaxy A13) and ONN tablet after confirming exact models, bootloader access and hardware documentation. Begin with safe boot and basic peripherals; pursue cellular modem integration, SIM, data, SMS and voice/VoLTE as longer-term goals using existing modem firmware where feasible. Consider other architectures when the shared design is proven.

## Security and reliability
Treat networking and external inputs as untrusted. Introduce appropriate privilege separation, memory protection, bounds checking, secure randomness, authenticated encrypted remote access and safe DMA handling. Document departures from the original trust model; do not claim security before validation. Keep installation and recovery safe, and never overwrite unrelated disks by default.

## Code review criteria
Every review should evaluate:
- Does the change preserve clarity and elegance? Is there a simpler correct solution?
- Does it keep shared code portable and platform-specific code isolated?
- Does it add unnecessary dependencies, duplication, memory use or boot overhead?
- Does it improve useful functionality without weakening security or reliability?
- Are performance claims measured and hardware support verified rather than assumed?
- Are tests, regressions, limitations and intentional departures documented?

Classify findings by severity and distinguish defects from optional improvements. Cite relevant files and propose the smallest effective correction. Record exceptions and trade-offs explicitly. Do not rewrite working code merely to satisfy stylistic preferences.

## Success
A small, understandable, secure-by-design operating system with useful hardware support, multiple architecture targets and optional specialized compute profiles, without losing the elegance that motivated the project.
