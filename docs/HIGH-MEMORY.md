# Memory above 2 GB

**Written by Codex on 31 December 2026, from reading the source at f55e267. Nothing in it was run. Claude Code checked none of the single entries yet: check each before relying on it.**

In short: ordinary data can use memory above 2 GB without rewriting the drivers, because the disk drivers copy through buffers of their own. Code, stacks and everything else stay below. The order: repair a possible overlap of device addresses and memory, make the drivers ask for low memory by name, add a second pool that nothing uses by itself, then move the disk cache into it. A test in QEMU for each step.

---

**I would enable a separate high-memory data pool, keep existing allocation defaults low initially, and move the disk cache backing store first.**

The encouraging finding is that the storage drivers already do much of the necessary work. NVMe, AHCI, USB storage and the additional SCSI controllers use intermediate buffers. IDE uses programmed I/O. I found no ordinary disk transfer that deliberately hands the physical address of the application's buffer straight to a DMA controller.

There are three more important obstacles than the 2 GB limit itself.

1. The virtual address space used for mapping devices can overlap high physical RAM.
2. Enabling the existing `sys_data_bp` mechanism changes allocation behaviour throughout the OS immediately.
3. Several drivers depend on getting low memory implicitly, including drivers that already write both halves of a DMA address.

This is a static source audit. I made no changes, built nothing and ran no CalicOS code or tests. The QEMU tests below are proposed tests. I have not consulted external hardware specifications, so device capabilities are limited to what the source establishes.

All file paths below are relative to `src/System/`.

**Confidence** — H means directly established by the code, M means the code supports the conclusion but some paths or hardware behaviour remain unverified, and ? means unresolved. Confidence in a 64-bit address write does not imply confidence that every supported physical device accepts it.

---

# 1. Device addresses and DMA

## 1.1 Storage

| File and lines | Driver and structure | Address reach in current code | Buffer origin | Recommended action | Confidence |
|---|---|---|---|---|---|
| `Kernel/BlkDev/DskNVMe.HC:90–91,133–136,176–179,232` | NVMe SQ PRP, admin submission/completion queue bases | 64 bits, both halves written | Private `nvk_mem`, including one-page bounce buffer | Keep existing copy. Explicitly allocate low initially. No address-format change required | H |
| `Kernel/BlkDev/DskAhci.HC:99–105,161–174,213–218` | AHCI PRDT data base, command table base, command list and received FIS bases | 64 bits, both halves written | Private `a->mem` and 64 KiB `a->buf` | Allocate low until controller address capability is established. Preserve bounce | H code, ? hardware |
| `Kernel/BlkDev/DskATA.HC:87–89,441,483,592` | IDE ATA/ATAPI data port | No system memory address sent to controller | Caller buffer or temporary DVD buffer, accessed by CPU | Nothing for DMA | H |
| `Kernel/KUtils.HC:255–303` | `RepInU16/32`, `RepOutU16/32` | 64-bit `RDI` and `RSI` loaded from arguments | Caller | Nothing | H |
| `Kernel/BlkDev/DskUsb.HC:950–1000,1057–1079` | USB mass storage CBW, data and CSW | Depends on host controller | Private `d->ctl`, `d->buf`, 64 KiB bounce | Preserve existing copying and make the allocation explicitly low | H |
| `Drivers/BusLogic.HC:70–79,95,115–120` | CCB data and sense addresses, outgoing mailbox and mailbox initialization | 32-bit fields | Private mailbox, CCB, sense and bounce | Keep low | H |
| `Drivers/LsiMpt.HC:116–124,143,160–184` | Fusion-MPT sense buffer, scatter/gather entry, request and reply FIFO | 32-bit writes | Private request, reply, sense and bounce | Keep low | H |
| `Drivers/MegaRaid.HC:38,55–63,72,97–117` | MFI frame, sense, scatter/gather, reply and queue information | 32-bit writes | Private frame, queues, sense and bounce | Keep low | H |
| `Drivers/Pvscsi.HC:31,80–88,111,131–148` | PVSCSI request data/sense addresses and ring page numbers | 64-bit request fields. Ring setup writes low 32 bits of page numbers, giving 44 address bits | Private rings, state, sense and bounce | Existing format sufficient for 16 GB. Keep low initially | H |
| `Drivers/VirtioBlk.HC:21,45–55,106–110,139` | Virtio block descriptor chain | 64-bit descriptor addresses, queue setup effectively 32-bit | Private header, bounce and status | Keep queue low or fix common queue setup. Preserve bounce | H |
| `Drivers/VirtioScsi.HC:19,42–61,83,114` | Virtio SCSI request/data/response descriptors | 64-bit descriptors, queue setup effectively 32-bit | Private request, response and bounce | Same as virtio block | H |
| `Drivers/Sdhci.HC:7–11,105–107,166–170,249–250` | SDHCI data port | No DMA in this implementation | Private software bounce buffer | Can stay on ordinary heap | H |

### NVMe and AHCI

Both have a useful existing design for this change.

NVMe writes the two halves of a buffer address separately.

```c
sq[6]=buf(I64)&0xFFFFFFFF;
sq[7]=buf(I64)>>32;
```

AHCI does likewise for the PRD, command table and controller base registers.

However, both allocate their DMA storage with unqualified `CAllocAligned`. That currently works because ordinary allocations are low.

Once ordinary allocations can be high, I would change these allocation sites explicitly.

| Site | Allocation |
|---|---|
| `DskNVMe.HC:232` | `nvk_mem=CAllocAligned(24576,4096)` |
| `DskAhci.HC:213` | Controller command/FIS storage |
| `DskAhci.HC:214` | 64 KiB transfer buffer |

I did not establish an AHCI 64-bit DMA capability check from the source. The presence of a high-half write is insufficient reason to let these allocations move automatically.

### The disk-cache distinction

`Kernel/BlkDev/DskBlk.HC:31–70` is important. On a cache miss, the block layer passes the destination buffer to the selected disk implementation. On a cache hit, it performs a memory copy.

In `Kernel/BlkDev/DskCache.HC`:

- Line 10 allocates the cache backing store.
- Line 93 copies a sector into a cache entry.
- Lines 157 and 167 copy cache entries into the requested buffer.

The cache backing store itself is therefore an excellent candidate for high memory. The storage driver does not need to know where the cache entry lives.

## 1.2 USB host controllers

| File and lines | Controller and structure | Address reach in current code | Buffer origin | Recommended action | Confidence |
|---|---|---|---|---|---|
| `Kernel/BlkDev/DskUsbL.HC:25–34` | Legacy allocation and `LPhys` | Explicit low heap, then address masked to 32 bits | Driver | Retain low allocation. Replace silent truncation with an assertion during development | H |
| `DskUsbL.HC:42–54,120–164,217–238` | EHCI qTD links and data pages, QH, periodic frame list, async list | 32 bits. High buffer words and segment register explicitly zero | Driver TDs, control, bulk and interrupt storage | Keep all low | H |
| `DskUsbL.HC:282–297,338–383,421–432` | OHCI TD current buffer/end/next, ED, HCCA and controller head registers | 32-bit fields | Driver | Keep all low | H |
| `DskUsbL.HC:469–481,515–573,587–621` | UHCI TD links and buffer, QH and frame-list base | 32-bit fields | Driver | Keep all low | H |
| `Kernel/BlkDev/DskUsb.HC:136–161,712–733` | xHCI DCBAA, scratchpads, command ring, event ring, ERST and dequeue pointer | 64-bit memory entries or both register halves written | Driver | Explicit low allocation until capability is checked | H code, ? hardware |
| `DskUsb.HC:263–271,601–634,802–821,854–868,1194–1216` | xHCI endpoint contexts, interrupt, control and bulk TRBs | Both address halves written | Driver in current use. Bulk helper accepts an arbitrary pointer | Preserve low buffers and enforce helper contract | H |
| `DskUsbL.HC:658–671,1018–1024,1093,1162,1212–1216` | Legacy control, touchpad, tablet, keyboard and mouse buffers | Through legacy 32-bit descriptors | Private `LAlloc` storage | Already appropriate | H |

There is a particularly useful separation in USB.

```c
U32 *LAlloc(I64 size,I64 align)
{
  return CAllocAligned(size,align,Fs->code_heap);
}
```

This is effectively the proposed low-memory DMA allocator already implemented locally.

The legacy controllers are in good shape provided this remains true.

The xHCI allocations need attention because they use the ordinary default heap.

| `DskUsb.HC` line | xHCI allocation |
|---|---|
| 156 | Transfer/command ring |
| 712 | DCBAA |
| 716–718 | Scratchpad array and pages |
| 724 | Event ring |
| 727 | Event ring segment table |
| 1000 | Storage bounce buffer |
| 1194–1196 | Input context, output context and control buffer |

The xHCI bulk helper at line 858 accepts `U8 *buf` and places that address in a TRB at line 868. Similarly, the legacy bulk helpers accept a pointer and put it into their TDs.

The current mass-storage calls pass the controller's own storage. A future USB function driver could accidentally violate this assumption. I would document and check it at the bulk interface.

Control transfers are handled more carefully. `XUsbCtl` copies through controller-owned storage, as does `LCtl` at `DskUsbL.HC:658–671`.

**Bluetooth:** I did not locate a separate Bluetooth HCI transport or Bluetooth DMA implementation in this checkout under `src/System`. I cannot give it an independent address-width classification. A USB Bluetooth implementation using these bulk routines would inherit their restrictions.

## 1.3 Network cards

| File and lines | Driver and structure | Address reach in current code | Buffer origin | Recommended action | Confidence |
|---|---|---|---|---|---|
| `Drivers/E100.HC:93,167–172,187–215,230–233` | Intel E100 command pointer, command block link and receive frame links | 32 bits | Private command and receive structures, inline packet data | Keep low | H |
| `Drivers/E1000.HC:65–73,155–164,176–193,262` | Intel E1000 and IGB receive/transmit descriptors, RDBA/TDBA | 64-bit packet addresses. Both ring bases have high halves forced to zero | Private rings and packet buffers | Keep low or program ring high halves after validation | H |
| `Drivers/NE2000.HC:10,44–64` | NE2000 remote DMA | Address is in card memory. CPU transfers data through port | CPU-accessed host buffer | Nothing for host DMA | H |
| `Drivers/NForce.HC:74,248–259,284–287` | NVIDIA receive/transmit rings and descriptors | Ring bases use both halves. Packet descriptor `addr_hi` explicitly zero | Private rings and buffers | Keep low or program descriptor high words after validation | H |
| `Drivers/PCnet.HC:34,115–144` | AMD PCnet initialization block, RDRA/TDRA and packet descriptors | 32-bit addresses. Initialization pointer split into two 16-bit CSR writes | Private | Keep low | H |
| `Drivers/RTL8139.HC:101–103` | Realtek receive buffer start and four transmit slot addresses | 32-bit register writes | Private ring and transmission buffers | Keep low | H |
| `Drivers/RTL8168.HC:63,341–350,375–378,447–448` | Realtek descriptor addresses and ring bases | 64-bit entries, both base halves written | Private | Current address representation is sufficient. Retain low until tested | H code, ? hardware variants |
| `Drivers/Tulip.HC:127–149,156–165` | Tulip buffer pointers and receive/transmit list bases | 32 bits | Private rings and buffers, including setup frame | Keep low | H |
| `Drivers/VirtioNet.HC:36,68–84` | Legacy virtio-net descriptor address and queue PFN | 64-bit buffer addresses. 32-bit PFN shifted by 12 gives 44 address bits | Private queue and packet buffers | Current representation covers 16 GB | H |
| `Drivers/Vmxnet3.HC:114–115,127–139,160–180,190–191,226–227` | VMXNET3 shared area, queue descriptions and packet descriptors | Queue descriptions use 64 bits. Shared-area base and packet addresses have zero upper words | Private | Keep low or program all high words after validation | H |

The network drivers are generally well positioned for this change. They already allocate dedicated controller-visible storage, generally using `adam_task->code_heap`.

A high address in a network application's data buffer does not by itself require a new networking bounce layer. The existing driver packet storage supplies that separation.

There are three different incomplete 64-bit implementations worth keeping distinct.

- **E1000** has full-width packet descriptors but low-only ring bases.
- **NForce** has full-width ring bases but low-only packet descriptors.
- **VMXNET3** has full-width queue pointers inside the shared structure but low-only shared structure and packet pointers.

Changing only the allocation of the packets or only the allocation of the rings would expose different failures on each.

## 1.4 Sound

| File and lines | Driver and structure | Reach | Buffer origin | Recommended action | Confidence |
|---|---|---|---|---|---|
| `Drivers/SB16.HC:8–12,114–123,150` | ISA DMA address, page and word count | Source explicitly says first 16 MB. Fixed `SB_BUF=0x80000` | Reserved fixed buffer | Leave alone. A generic low-2-GB allocator is insufficient | H |
| `Drivers/AC97.HC:30,103–115` | Buffer descriptor list base and descriptor data addresses | 32 bits | Private low PCM and descriptor list | Keep low | H |
| `Drivers/ES1370.HC:77–92` | DAC2 frame address register | 32 bits | Private low PCM | Keep low | H |
| `Drivers/HDA.HC:48,252–255,260–271,290–296` | CORB, RIRB, stream BDL and BDL entries | 64-bit BDL data entries. All three controller base high halves forced to zero | Private low rings, list and PCM | Keep low or implement validated high-half programming | H |
| `Drivers/VirtioSnd.HC:21,38–42,172–180` | Control and PCM virtqueue descriptors | 64-bit descriptors, common queue setup effectively 32-bit | Private request, response, PCM, header and status | Keep queue low or fix common setup | H |

The mixer can continue working with high-memory source data while the final hardware-facing PCM buffer remains low.

SB16 must retain its special handling. It is an example of why a generic DMA allocator may eventually need a maximum-address argument.

## 1.5 Virtio common code, input and video

| File and lines | Device or structure | Reach | Buffer origin | Recommended action | Confidence |
|---|---|---|---|---|---|
| `Drivers/VirtioPci.HC:86–91` | Modern virtqueue descriptor, available and used ring bases | Three 64-bit register pairs with all upper halves written as zero | Driver queue allocation | Keep low or write all three high halves | H |
| `Drivers/VirtioInput.HC:23,170` | Input event descriptor | 64 bits, queue restriction above | Private events | Keep queue low | H |
| `Kernel/Display.HC:90–110,132,160` | Early EFI framebuffer | Rejects framebuffer above 4 GB, uses uncached alias | Firmware/device memory | No change for high ordinary data | H |
| `Adam/Gr/GrDisp.HC:51–98,218–231` | EFI framebuffer and software display buffers | `MmioMap` accepts 64-bit physical address. Software buffers are ordinary memory | Device framebuffer and private CPU rendering storage | Permit software buffers high after mapping fix | H |
| `Boot/UEFI/LdrSplash.HC:97–100` | Loader splash framebuffer | Explicit below-4-GB check | Firmware framebuffer | Independent loader limitation | H |
| `Kernel/Display.HC:83,195,284–306` | VGA text and graphics | CPU accesses fixed device memory | Software image and display memory | Nothing for DMA | H |

The common modern virtio setup is especially clear.

```c
*(v->common+32)(U32 *)=desc;
*(v->common+36)(U32 *)=0;
*(v->common+40)(U32 *)=avail;
*(v->common+44)(U32 *)=0;
*(v->common+48)(U32 *)=used;
*(v->common+52)(U32 *)=0;
```

All three zeroes would need to become the corresponding high words to support queues above 4 GB.

Legacy virtio-net is different. Its queue address is a page number, so its 32-bit field does not impose a 4 GB byte-address limit.

### Device audit conclusion

I would preserve the existing controller-facing allocations below 2 GB for the first release of high-memory support.

There is no immediate requirement to teach every controller to DMA above 4 GB. New ordinary data capacity can be obtained while retaining the current hardware-facing address range.

The highest-priority driver changes are the implicit allocations in NVMe, AHCI and xHCI. Most of the additional drivers already explicitly use the low code heap.

---

# 2. Other address-width problems

## 2.1 The most serious issue — device mappings can consume RAM

**Confidence H. This should be fixed before enabling high allocations.**

The kernel page-table setup builds an identity mapping for the physical address range rounded up to a gigabyte, plus an additional 4 GB.

`Kernel/Mem/PageTables.HC:15–24`:

```asm
ADD EAX,0x3FFFFFFF
ADC EDX,0
AND EAX,~0x3FFFFFFF
INC EDX
```

The additional 4 GB is for the uncached alias.

`Kernel/KMain.HC:59` and `Kernel/KEnd.HC:58` initialize:

```c
dev.mem64_ptr=mem_mapped_space;
```

`Kernel/Mem/MemPhysical.HC:138–148` then consumes four gigabytes for `dev.uncached_alias`.

The problem comes from `Mem64DevAlloc`, lines 108–124.

```c
a=dev.mem64_ptr-=1<<30;
```

It grows downwards, with no visible lower-bound check against physical RAM.

`Kernel/BlkDev/DskNVMe.HC:25–41`, `MmioMap`, uses this allocator for device registers above 4 GB and replaces the existing page-table entries with mappings of the requested device.

For example, suppose the physical address space ends exactly at 8 GB.

```text
12 GB   ┌─────────────────────────────┐
        │ Uncached alias of 0–4 GB    │
 8 GB   ├─────────────────────────────┤
        │ Next 1 GB MMIO allocation   │  ← overlaps identity RAM
 7 GB   ├─────────────────────────────┤
        │                             │
        │ High data memory             │
 2 GB   ├─────────────────────────────┤
        │ Low code and driver memory  │
 0 GB   └─────────────────────────────┘
```

Today the allocator does not use the affected high RAM. Once it does, a high BAR mapping could replace a live RAM mapping.

The actual overlap depends on the firmware memory map and the order in which devices are initialized.

This matters beyond NVMe. `MmioMap` also has these callers.

| File | Use |
|---|---|
| `Kernel/BlkDev/DskAhci.HC:268` | AHCI registers |
| `Kernel/BlkDev/DskUsb.HC:667` | xHCI registers |
| `Kernel/BlkDev/DskUsbL.HC:183,404` | EHCI and OHCI registers |
| `Drivers/VirtioPci.HC:27` | Virtio BAR |
| `Drivers/Vmxnet3.HC:74–75` | Two VMware BARs |
| `Drivers/Pvscsi.HC:125` | PVSCSI registers |
| `Drivers/Sdhci.HC:225` | SD controller registers |
| `Adam/Gr/GrDisp.HC:223` | EFI framebuffer |

### Recommended fix

Reserve separate virtual space for all three uses.

```text
[0, rounded_physical_top)          Identity mapping
[rounded_physical_top, ...)       Additional device mapping windows
[... , mapped_space)              4 GB uncached alias
```

For example, an additional 16 GB of virtual device windows would be inexpensive in page-table storage with 2 MB pages. The exact reserve is an implementation choice.

`Mem64DevAlloc` should refuse an allocation that would go below the rounded physical top.

I would also avoid allocating a second 1 GB window for a physical gigabyte that is already mapped, although that optimization can wait.

The important invariant is that allocating a device mapping must never alter the identity mapping of a page belonging to either heap.

## 2.2 Physical memory discovery and page tables

| File and lines | Finding | Assessment | Confidence |
|---|---|---|---|
| `Kernel/KStart16.HC:119–146` | BIOS E820 maximum end address calculated with `ADD/ADC`, comparison with `SUB/SBB`, stored as two words | Already handles addresses above 4 GB | H |
| `Kernel/KernelA.HH:446` | `mem_physical_space` is `U64` | Good | H |
| `Boot/UEFI/LdrMap.HC:25–44,101–125,143` | EFI ranges and maximum physical end use 64-bit values | Good for high memory, subject to table capacity | H |
| `Boot/UEFI/LdrKernel.HH:43–44` | Maximum 45 handed-off E820 ranges | May omit usable memory on fragmented firmware maps | H |
| `Boot/UEFI/LdrMap.HC:72–102,215–223` | Firmware ranges can be reduced or omitted | Check omitted ranges and reservations before trusting high pool | M |
| `Boot/UEFI/LdrExit.HC:43–80` | Temporary loader mapping built from loader requirements, minimum 4 GB, maximum 512 GB | Separate from final kernel mapping. No need to identity-map all RAM here if unused by loader | H |
| `Kernel/Mem/PageTables.HC:15–51` | Calculates mapped size and page counts with paired 32-bit arithmetic | Suitable for 4, 8 and 16 GB | H |
| `Kernel/Mem/PageTables.HC:59–86` | Page table storage addresses and heap base calculated with 32-bit registers | Table storage must remain low. Counts sufficient for target sizes | H |
| `Kernel/Mem/PageTables.HC:100–151` | Physical page entries store `EAX` and `EDX`, with carry propagation | Can map above 4 GB | H |
| `Kernel/Mem/PageTables.HC:198–204` | Page lookup uses the full address index | No apparent 4 GB truncation | H |
| `Kernel/Mem/MemPhysical.HC:108–148` | Device mappings consume the top of the virtual space | Must separate from RAM | H |

The final page-table generator is substantially ready for 16 GB. Its use of 32-bit registers reflects the execution mode in which it runs. The high physical address is preserved explicitly.

The 32-bit page-table **storage addresses** are fine while the tables themselves remain low.

I would verify that the early low-memory reservation accommodates the larger page tables, particularly after reserving additional MMIO windows.

## 2.3 The allocator is already partly designed for two pools

`Kernel/Mem/BlkPool.HC` contains the old structure for separate code and data pools.

There are two reasons it is currently inactive.

At lines 51–68 the calculation of `total` is limited to 2 GB.

```c
I64 i,total,lo,hi,code_heap_limit,max=0x80000000;
```

Then:

```c
code_heap_limit=total;
```

Consequently this condition at line 85 is always false.

```c
if (code_heap_limit<total)
```

The code at lines 85–108 is therefore dormant.

**I would not simply make that condition true.**

There are differences between the active and inactive implementations.

| File and lines | Finding | Required change | Confidence |
|---|---|---|---|
| `BlkPool.HC:29–47` | `BlkPoolAddFree` subtracts reservations and duplicate usable ranges, aligns boundaries, then hardcodes `sys_code_bp` | Add a destination pool parameter | H |
| `BlkPool.HC:51–68` | Physical extent and low heap limit are conflated | Calculate physical extent independently | H |
| `BlkPool.HC:60` | Safe mode limits memory to 128 MB | Preserve, including disabling high pool | H |
| `BlkPool.HC:70` | `mem_heap_limit` becomes low heap end | Preserve its code-address meaning | H |
| `BlkPool.HC:85–108` | High pool initialization uses raw firmware ranges without the low pool's overlap subtraction | Replace with shared sanitized range handling | H |
| `BlkPool.HC:98–100` | Initializes high pool metadata in the first candidate range and immediately changes `Fs->data_heap` | Validate alignment and minimum size. Separate registration from default assignment | H |
| `Kernel/Mem/MemPag.HC:11–26` | Default page allocation uses `sys_code_bp`; explicit pool supported | Useful existing interface | H |
| `Kernel/Mem/MemPag.HC:139–192` | Task allocations and releases carry heap pool information | Dual-pool structure already present | H |
| `Kernel/Mem/HeapCtrl.HC:1–5` | Heap controller itself can be allocated through Adam's ordinary heap | Audit bootstrap ordering | M |
| `Kernel/KTask.HC:254–265` | New tasks get low task structure and code heap, but automatically use `sys_data_bp` if available | Prevent automatic switch during initial rollout | H |
| `Kernel/KTask.HC:441–443` | Task destruction already handles separate heaps | Good starting point | H |

There is a subtle initialization issue with the first high range.

`BlkPoolInit` places its own control structure at the beginning of the range. The range must already have been sanitized, page-aligned and checked for sufficient size. A small or overlapping first E820 entry cannot safely be used blindly.

### Allocation sizes versus addresses

`Kernel/KernelA.HH:2864` declares `CMemBlk.pags` as `U32`, and `MAllocFree.HC:65,103,113–114` manipulates that count with 32-bit instructions.

That is a page count. It does not hold a pointer.

For 16 GB, the count is comfortably representable. I would leave it alone.

Similarly, a maximum individual file size or allocation size of 2 GB does not prevent using 16 GB through many smaller allocations.

## 2.4 Ordinary allocation defaults have a large blast radius

`Kernel/Mem/MAllocFree.HC:16–22` resolves a task argument to its data heap.

That means switching `task->data_heap` changes all of the following.

- `MAlloc(size)`
- `CAlloc(size)`
- `MAlloc(size,task)`
- `AMAlloc(size)`
- `ACAlloc(size)`
- Unqualified aligned allocation
- Most strings, documents and temporary memory
- Some driver allocations
- Task stacks and other kernel state

The aligned allocation wrappers at `MAllocFree.HC:424–447` use a full-width pointer and an `I64` adjustment stored immediately before the aligned result. This looks suitable for high pointers.

The important part is that adding a non-null `sys_data_bp` is already observable elsewhere in the kernel.

For the initial rollout I would use a distinct opt-in high pool, or guard the automatic assignments with a separate flag.

## 2.5 Kernel assembly, interrupts and task state

| File and lines | Address or instruction | Assessment | Confidence |
|---|---|---|---|
| `Kernel/KInts.HC:3` | `DU32 &IntMPCrash` | Low code reference, retain | H |
| `Kernel/KInts.HC:186–195` | Generated `JMP I32` to `INT_FAULT` | Already explicitly code-heap allocated | H |
| `Kernel/KInts.HC:215–220` | Patches `MOV EAX,&dev` with `U32` address | `dev` must remain low | H |
| `Kernel/KInts.HC:113,143–144` | Interrupt target assembled/disassembled in pieces | Includes upper address bits | H |
| `Kernel/KInts.HC:205–212` | IDT allocated with ordinary `CAlloc`, loaded through `LIDT` | Keep low initially; audit descriptor base and all assembly consumers | M |
| `Kernel/KTask.HC:102` | Task stack allocated through task heap | Would move high automatically | H |
| `Kernel/KTask.HC:211` | FPU state allocated through task heap | Would move high automatically | H |
| `Kernel/KTask.HC:248–265` | `CTask` deliberately allocated from code heap | Preserve | H |
| `Kernel/MultiProc.HC:79–87` | TSS and interrupt stacks use ordinary allocation | Keep low pending TSS, GDT and startup audit | M |
| `Kernel/MultiProc.HC:366` | CPU structures explicitly code-heap allocated | Preserve | H |
| `Kernel/PCIBIOS.HC:8–38,117–118` | BIOS32 code and 32-bit register state | Keep BIOS-facing objects low | H |
| `Kernel/Mem/MAllocFree.HC:16–31,65–114` | Heap pointers in full registers, page counts in 32-bit registers | No pointer truncation identified here | H |

I would explicitly leave the ordinary kernel task stacks low in the first version. Even if the scheduler stores full-width `RSP`, there are additional consumers in task initialization, exceptions, context switching, stack inspection, debugging and multiprocessor startup.

I have not established that every one of those paths tolerates an arbitrary high stack.

## 2.6 Compiler, assembler, linker and symbols

The code heap needs to include more than executable instructions.

It also needs to cover objects whose addresses are embedded in generated machine code as 32-bit absolute addresses or signed displacements.

| File and lines | Finding | Recommendation | Confidence |
|---|---|---|---|
| `Kernel/KernelA.HH:399–401` | Binary absolute-address table contains `U32` entries | Keep existing module layout and low relative offsets | H |
| `Kernel/KLoad.HC:45–46` | `IET_REL_I32` and `IET_IMM_U32` patches | Keep referenced targets within their encoding range | H |
| `Kernel/KLoad.HC:101–125` | 32-bit absolute patching and code-heap globals | Keep low | H |
| `Kernel/KLoad.HC:131–146` | Separate 64-bit heap-global allocation and patch handling | Candidate for high data after verification | M |
| `Kernel/KLoad.HC:202–212` | Distinct code/data heaps explicitly handled when loading a module | Existing dual-heap support | H |
| `Compiler/CMain.HC:201,352,452` | Executable buffer code allocation and relative range checks | Retain | H |
| `Compiler/PrsLib.HC:58,75,313` | Class/function metadata and generated code explicitly use code heap | Preserve | H |
| `Compiler/PrsStmt.HC:325,349,390–395` | Global symbols and some global data allocated low | Preserve short-address globals | H |
| `Compiler/PrsVar.HC:157,197,581` | Global/static storage explicitly code-heap allocated | Preserve initially | H |
| `Compiler/BackA.HC:89–95,149,240,289` | Signed 32-bit immediate/displacement decisions | Verify high pointer constants and dereferences in generated code | M |
| `Compiler/BackLib.HC:336,489–498,565` | Distinguishes signed and unsigned 32-bit immediate ranges | Test boundaries and full-width fallback | M |
| `Compiler/BackC.HC:626,722` | Signed-range handling and sign-extended jump table addresses | Preserve low kernel code and existing ring 3 layout | H |
| `Compiler/AsmResolve.HC:22` | Signed displacement range check | Correct restriction for applicable instructions | H |
| `Compiler/OptPass789A.HC:348` | Out-of-range reference handling | Exercise with high-memory pointer operands | M |

### Debug information

`Kernel/KernelA.HH:724–728`:

```c
class CDbgInfo
{
  U32 min_line,max_line;
  U32 body[1]; //Code heap is 32-bit value
};
```

The compiler fills this table at `Compiler/OptPass789A.HC:28–34,1100–1101,1171–1173`.

This is a genuine 32-bit address representation. It is suitable for the existing location of kernel code.

The debug table itself could live above 4 GB, provided every reference to the table is full-width. Its entries must continue to describe low code addresses.

`Compiler/CHash.HC:14–15,52–53` and `Compiler/PrsExp.HC:343–344` consume these entries.

I would not widen the debug format as part of this work.

### The compiler test that matters most

There are two independent thresholds.

| Address | Risk |
|---|---|
| `0x000000007FFFFFFF` | Last positive signed 32-bit address |
| `0x0000000080000000` | Sign-extension problems begin |
| `0x00000000FFFFFFFF` | Last unsigned 32-bit address |
| `0x0000000100000000` | Actual 32-bit truncation |
| `0x0000000180000000` | Both high-word loss and sign-extension mistakes are observable |

For example:

```text
Correct pointer                0x0000000181234000
Truncated through U32          0x0000000081234000
Sign-extended through I32      0xFFFFFFFF81234000
```

Successful operation between 2 and 4 GB would establish only part of what is needed.

## 2.7 Pointer validity checks, sentinels and tagging

| File and lines | Finding | Action | Confidence |
|---|---|---|---|
| `Kernel/KernelA.HH:37–41` | `INVALID_PTR` is `I64_MAX` | Leave unchanged | H |
| `Kernel/KTask.HC:340` | Machine-code sentinel comparison | Full pointer comparison, preserve | H |
| `Kernel/KLoad.HC:181–203` | Module load-address sentinel | Preserve | H |
| `Kernel/KDbg.HC:447–487` | Debug instruction-address sentinel | Preserve | H |
| `Kernel/KDbg.HC:1–14` | `ChkPtr` accepts addresses through `mem_mapped_space` and checks present bit | Already accepts high mappings. Improve distinction between RAM and device memory | H |
| `Kernel/KDbg.HC:16–29` | `ChkCodePtr` limited to `mem_heap_limit` | Keep low code limit | H |
| `Kernel/KDbg.HC:31–44` | `ChkOnStk` with no explicit task treats low heap range as possible stack | Must change if stacks move high | H |
| `Kernel/Mem/MAllocFree.HC:424–447` | Aligned memory uses negative 64-bit adjustment before result | Looks suitable for high pointers | H |
| `Kernel/BlkDev/DskUsbL.HC:31–34` | `LPhys` turns NULL into terminator 1 and truncates pointers | Require low addresses, assert before conversion | H |
| `Kernel/Ring3.HC:156–162,208–212` | Page entries combine address and low flag bits, mask preserves physical bits through bit 51 | Suitable for target RAM | H |

`INVALID_PTR` is:

```c
#define INVALID_PTR I64_MAX
```

It is not the conventional 32-bit `0xFFFFFFFF` sentinel. Ordinary 4–16 GB pointers cannot collide with it.

A separate issue is that `ChkPtr` uses `<=mem_mapped_space`, even though the top of a mapped interval is normally exclusive. I would review that boundary while modifying the map.

`ChkPtr` also cannot establish that a present page is usable heap RAM. The kernel identity maps holes and device address ranges. For allocator validation I would add a separate range-membership check.

I did not establish a general-purpose heap pointer tag using bit 31, bit 32 or the upper 32 bits. USB descriptor flags and page-table flags are concrete low-bit tagging schemes and have to be preserved. I cannot exclude additional application-specific pointer packing elsewhere in the tree.

## 2.8 Ring 3

Ring 3 already has a mechanism allowing low or high physical storage behind a distinct user virtual address.

`Kernel/KernelA.HH:3994–4003` defines:

```c
#define R3_BASE       0x8000000000
#define R3_HEAP       (R3_BASE+R3_SIZE)
#define R3_HEAP_MAX   0x10000000
#define R3_IMG        0xFFFFFFFF80000000
#define R3_IMG_MAX    0x8000000
```

The existing layout deliberately uses high virtual addresses.

| File and lines | Finding | Assessment | Confidence |
|---|---|---|---|
| `Kernel/Ring3.HC:156–162` | Page-table walk uses 64-bit entries and `0xFFFFFFFFFF000` physical mask | Handles above 4 GB | H |
| `Kernel/Ring3.HC:167–180` | `R3UserOk` checks user virtual ranges, length and permissions | No need to enlarge for high physical backing | H |
| `Kernel/Ring3.HC:182–199` | `R3Block` checks `sys_data_bp`, falls back to code pool, but allocates using `adam_task` | Pool accounting and actual allocation must agree | H |
| `Kernel/Ring3.HC:202–212` | `R3Map` installs full-width physical page addresses | Suitable | H |
| `Kernel/Ring3.HC:610–624` | Requires PML4 entries 1 and 511 to remain free in the kernel | Preserve when enlarging MMIO mapping | H |
| `Kernel/Ring3.HC:695–706` | Root table, stack, kernel storage and other pages allocated during process creation | Audit before global switch | H |
| `Kernel/Ring3.HC:766–806` | Both 32-bit and 64-bit relocation forms | Existing image address model must be retained | H |
| `Kernel/Ring3.HC:851–860,892–895` | Program, task copy and display page mapped from `R3Block` storage | Physical storage can move independently of virtual image address | H |

There is an important trap in `R3Block`.

```c
CBlkPool *bp=sys_data_bp;
if (!bp) bp=sys_code_bp;
```

It uses that pool for the free-memory check, but then uses:

```c
b=MAlloc((pages+1)<<12,adam_task);
```

If the high pool exists and Adam's default allocation remains low during a staged rollout, the check and allocation refer to different pools.

Fix that before exposing `sys_data_bp` globally.

I would keep the existing 256 MB ring 3 heap limit initially. Giving programs high physical backing and increasing their permitted virtual allocation are independent changes.

Also, ring 3 user virtual pointers must never be handed directly to a controller as physical addresses. The kernel must copy or translate them. The existing private storage buffers make copying particularly practical.

---

# 3. Recommended implementation order

## Step 1 — Correct the address-space layout

**Risk: low to moderate. No allocator behaviour change yet.**

- Reserve explicit virtual space for additional MMIO mappings.
- Keep the existing four-gigabyte uncached alias.
- Give `Mem64DevAlloc` a lower bound.
- Maintain an exclusive physical identity-map limit.
- Preserve ring 3's PML4 entries.
- Verify that the larger page tables fit in the early reserved area.

### QEMU test

Boot with 4, 8 and 16 GB, using BIOS and UEFI where available.

Print:

```text
Physical top
Identity map end
Device window start
Device window end
Uncached alias start
Mapped space end
Early heap base
```

Check the leaf entries for representative usable pages above 2 GB and above 4 GB before and after mapping devices.

A RAM page's physical mapping must be identical before and after a new MMIO window is allocated.

Also test exhaustion of the device window. It should return failure safely.

## Step 2 — Introduce explicit allocation interfaces

**Risk: low. Keep all existing allocation defaults.**

I would start with interfaces along these lines.

```c
U8 *MAllocLow(I64 size,CTask *task=NULL);
U8 *CAllocLow(I64 size,CTask *task=NULL);

U8 *MAllocLowAligned(I64 size,I64 alignment,CTask *task=NULL);
U8 *CAllocLowAligned(I64 size,I64 alignment,CTask *task=NULL);

U8 *MAllocHigh(I64 size);
U8 *CAllocHigh(I64 size);
```

Initially the high allocation can use one persistent heap controlled by Adam, backed by a dedicated high pool.

The low wrappers can resolve to the appropriate task's existing code heap. There is no need to implement a new low-memory allocator.

I would keep `Free`, `MSize` and related operations shared if their existing heap ownership metadata passes testing.

For the first version:

| Allocation | Policy |
|---|---|
| Compiled code and generated stubs | Low |
| Short-address globals | Low |
| Task structures and CPU structures | Low |
| Kernel and interrupt stacks | Low |
| Controller-facing DMA | Low |
| SB16 | Existing fixed low buffer |
| Existing unqualified allocations | Low |
| Explicit high allocations | High |

An eventual DMA-specific API could accept a maximum permitted address, but it is unnecessary for the first change.

### QEMU test

Convert the implicit DMA allocations identified above to explicit low allocation before obtaining any high memory.

Run the existing driver sweep with normal memory.

For every controller-visible buffer, validate:

```text
base < 0x80000000
size <= 0x80000000 - base
```

Checking the entire extent catches a buffer that starts low but ends outside the permitted range.

## Step 3 — Build the high pool without switching task defaults

**Risk: moderate.**

Refactor the common E820 processing.

Conceptually:

```text
usable range
    subtract reserved ranges
    subtract duplicate usable ranges
    align inward to pages
    split at 2 GB
        lower part → code pool
        upper part → high data pool
```

Use the same sanitized range logic for both pools.

Additional requirements:

- The high pool must not include any firmware reservations.
- Its metadata must occupy verified usable memory.
- Preserve the 128 MB safe mode.
- With no trustworthy E820 map, retain the existing conservative low-only behaviour.
- Preserve the current low heap limit for code checks.
- Do not automatically change task data heaps.
- Keep allocations modest individually until size calculations have been exercised.

A useful initial implementation would have a separate `sys_high_bp` and `sys_high_heap`, leaving `sys_data_bp` inactive. This avoids triggering the existing automatic behaviour in `KTask` and `Ring3`.

Alternatively, retain `sys_data_bp` and put the automatic task assignment behind an explicit rollout flag. The former is easier to isolate for an initial experiment.

### QEMU test

Use at least:

| QEMU RAM | Purpose |
|---|---|
| 1024 MB | No high pool available |
| 2048 MB | Boundary and empty-pool behaviour |
| 3072 MB | Signed 32-bit boundary |
| 4096 MB | PCI holes and any remapped RAM |
| 8192 MB | Genuine above-4-GB allocations |
| 16384 MB | Larger page counts and sustained allocation |

Explicitly report the addresses the allocator returns. QEMU's configured RAM amount alone does not prove that an allocation landed above a particular boundary.

Exercise:

- Allocation and free in random order.
- Zeroed allocations.
- Aligned allocations.
- `MSize`.
- `MemSet`, `MemCpy`, `MemCmp`.
- Linked lists with alternating low and high nodes.
- Allocations with identical low 32 address bits where possible.
- Multiple CPUs allocating concurrently.
- Exhaustion and recovery.
- Canary checks on low-memory allocations.

Fill high memory with address-dependent patterns. This gives a better chance of catching aliases than filling every page with the same constant.

## Step 4 — Move the disk cache backing store

**Risk: low relative to the other useful consumers.**

The first production use I recommend is this allocation.

`Kernel/BlkDev/DskCache.HC:10`:

```c
base=AMAlloc(size_in_U8s);
```

Change only the backing allocation to use the high heap when available. Leave `ctrl` and `table` low at first.

```text
Low memory                         High memory

cache_ctrl ─────────────────────► cache entries
cache_hash_table ────────────────► cache entries
                                   sector bodies
                                   LRU links
```

The cross-address links are valuable tests of full-width pointer handling.

The existing cache already has allocation-failure handling and uses `MSize` on the cache base.

I would begin with a 32 or 64 MB cache explicitly placed above 4 GB, then increase it to 256 MB and 512 MB after validation.

Avoid immediately testing a single multigigabyte allocation. That combines address-width testing with individual allocation-size and contiguous-memory questions.

### QEMU test

For each available disk backend:

1. Boot with the original low cache and obtain reference file checksums.
2. Boot with the cache backing store forced above 4 GB.
3. Repeatedly read the same files.
4. Read enough different files to force cache eviction.
5. Exercise partial cache hits at the beginning and end of a request.
6. Resize and disable the cache repeatedly.
7. Verify checksums.
8. Verify low-memory driver buffer addresses remain unchanged.

Use disposable QEMU disk images for write, invalidation and readback tests if authorized separately. No real-disk work is needed.

## Step 5 — Allow high caller buffers through the storage interface

**Risk: moderate.**

This is a distinct test from moving the cache.

Allocate a high destination and call the normal block-read path directly. That exercises the copies between low DMA buffers and high caller memory.

Test request sizes around the existing driver boundaries.

| Driver | Useful test boundary |
|---|---|
| NVMe | 4096 bytes |
| AHCI | 65536 bytes |
| USB storage | 65536 bytes |
| IDE | Sector and multi-sector PIO |
| SCSI and virtio | Existing per-driver bounce limit |

For each boundary, use one sector below, exactly at, and one sector above the transfer chunk size.

Check the first and last sector as well as the complete result. Include unaligned caller addresses, since the driver bounce buffer is responsible for any hardware alignment.

## Step 6 — Move larger software-only data

I would next allow selected large allocations from the graphics and document systems.

| Consumer | Priority | Reason |
|---|---|---|
| Disk cache body | First | Central allocation, existing copies, measurable benefit |
| Large software graphics buffers | Second | Dense CPU-accessed data, easy visual and checksum tests |
| File contents and document binary data | Third | Ordinary byte storage, many useful workloads |
| Ring 3 heap backing pages | Fourth | Existing physical-to-virtual mapping mechanism |
| Document structures and editor objects | Later | Many cross-links, callbacks and task ownership paths |
| All ordinary task heaps and stacks | Last | Widest impact |

`Adam/Gr/GrDisp.HC:226–227` is a useful second candidate. The software display buffers are large and separate from the physical framebuffer.

For documents, I would move large text or binary allocations before changing all document control structures.

### QEMU test

- Allocate a high framebuffer-sized buffer, draw into it and compare against a low-memory rendering.
- Open and edit documents with long text and embedded binary objects.
- Copy, paste, save to a disposable image, reload and compare.
- Exercise closing documents and terminating their owning tasks.
- Verify that used high memory returns to the expected baseline.

## Step 7 — Ring 3 physical backing

**Risk: moderate to high.**

Direct `R3Block` allocations to a known heap so the reserve check and actual allocation agree.

Initially move user heap backing pages only. Keep page tables and kernel stacks low until separately verified.

There is no need to change the user-visible address constants or binary relocation formats.

### QEMU test

- Run the existing ring 3 tests with low and high physical backing.
- Confirm through a page-table walk that a user heap page maps above 4 GB.
- Exercise read, write, file access, drawing and task termination.
- Verify invalid user pointers are still rejected.
- Verify a process cannot access arbitrary high physical RAM.
- Exercise memory exhaustion and confirm kernel memory reserves survive.

## Step 8 — Decide whether to make high data the default

Only after the earlier stages succeed would I enable the existing separate `task->data_heap` path widely.

Before that change:

- Pin the remaining kernel stacks and hardware structures that need low addresses.
- Audit all compiler and assembler paths that generate address constants.
- Resolve stack validity checks.
- Verify TSS/GDT and multiprocessor startup.
- Confirm correct automatic cleanup of both heaps.
- Confirm that no default driver allocation has been missed.
- Review memory reporting and reserve calculations.

This is an independent decision. CalicOS could gain most of the practical benefit of additional memory without ever making every ordinary allocation high by default.

---

# 4. What remains uncertain

I would not describe the source tree as completely certified for arbitrary high pointers.

The following are the main outstanding questions from this audit.

| Question | Status |
|---|---|
| Does every supported AHCI controller accept 64-bit data addresses? | Not established |
| Does every supported xHCI controller accept 64-bit DMA? | Not established |
| Do all supported NIC revisions implement every high address field in their descriptors? | Not established |
| Is there a separate Bluetooth transport elsewhere outside the examined system sources? | Not established |
| Can every kernel task and interrupt stack be moved above 4 GB? | Not established |
| Do all compiler optimizations preserve high pointer constants and conversions? | Requires generated-code tests |
| Are there additional implicit pointer-to-integer assignments or packed pointers outside the identified sites? | Cannot rule out through source search alone |
| Does every firmware map reduction retain the necessary reservations on highly fragmented machines? | Requires further verification |
| Does every high-memory device mapping fit the reserved virtual space? | Requires explicit bound and testing |
| Can a single allocation larger than 2 GB be supported safely? | Separate issue, unnecessary for initial goal |

The device tables cover the identifiable host-memory transfer implementations I found in the kernel and driver sources. The non-driver portion is a focused static audit, not an exhaustive semantic proof of every implicit Calico C conversion or assembly operand in the entire OS.

# Bottom line

The smallest useful change is quite contained.

1. Fix the MMIO window overlap.
2. Make NVMe, AHCI and xHCI DMA allocations explicitly low.
3. Create an opt-in high data pool using sanitized E820 ranges.
4. Keep code, task defaults and stacks low.
5. Move `DskCache.HC:10` to the high pool.
6. Test with genuine above-4-GB addresses.

**The existing disk bounce buffers are the strongest reason to start with the disk cache.** They allow CalicOS to benefit from 4, 8 and 16 GB machines without requiring a simultaneous rewrite of every storage controller or a change to its executable address model.== 3. stage 1: the bootstrap kernel and compiler build the system from src/
12:48
