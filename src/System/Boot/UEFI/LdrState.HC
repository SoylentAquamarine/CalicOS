// CalicOS loader, shared part: its variables. Needs LdrKernel.HH.
// Its model: tools/uefi/loader.c, the C loader that images had before.
//
// An EFI project has no global variables, so everything that must survive
// between functions is in one class, CLdr, in the zero-filled end of .data.
// LDR_SLOT holds its address, and the firmware relocates that address.
// Every function that needs it starts with  CLdr *l=LDR;
#define LDR             (*LDR_SLOT(CLdr **))
#define LDR_LOG_SIZE    16384

// GOP handoff to the kernel (CALICOS_EFI_INFO in loader.c).
#define LDR_SIG         0x49464554 //'TEFI'
#define LDRm_SCALED     1 //Keep 640x480 drawing, enlarged
#define LDRm_TRIAL      2 //Size from \VIDEONEW.TXT: ask whether to keep it
#define LDRm_SPLASH     4 //The start-up picture is on the screen

class CLdrCpu
{//LDR_CPU_TABLES fills it in: what the firmware uses.
  U64i cr3;
  CLdrGdtr gdt,idt;
};

class CLdrCalls
{//The routines in LdrMachine.HC, as LDR_CALLS lists them. An efiapi pointer
 //takes no label, so they are called through l->calls. A test can put its own
 //routines there and see what the loader does to the hardware.
  U0 efiapi (*halt)();
  U32i efiapi (*in32)(U64i port);
  U0 efiapi (*out32)(U64i port,U32i v);
  U32i efiapi (*read32)(U64i at);
  U0 efiapi (*write32)(U64i at,U32i v);
  U0 efiapi (*cpu_tables)(CLdrCpu *cpu);
  U0 efiapi (*own_tables)(U64i pml4); //Also turns interrupts off
  U0 efiapi (*enter)(U64i gdtr,U64i entry); //Never returns
  U64i efiapi (*ticks)();
  U0 efiapi (*fill8)(U64i at,U64i n,U64i dots);
  U32i efiapi (*in16)(U64i port);
  U0 efiapi (*out16)(U64i port,U32i v);
};

class CLdr
{
  CEfiSystem *st;
  CEfiBoot *bs;
  CEfiRuntime *rt;
  EFI_HANDLE image;
  CEfiFile *root;       //Root of the loader's own volume, 0 until opened
  CEfiFile *boot_dir;   //Only for a verified layout marker
  U64i no_trials;
  U64i kernel_base,kernel_pages;
  CEfiTextInEx *key_ex; //Reports held Shift keys, 0 if the firmware can't
  EFI_EVENT timer;      //Runs SplashPoll. Close it before leaving!
  U64i self_lo,self_hi; //This image in memory
  U64i stack_at;        //About where the stack is
  U64i kernel_size;
  U64i kernel_at;       //Where it was read
  U64i staged;          //1: not where it runs, move it after ExitBootServices
  U64i entry;           //CORE0_32BIT_INIT, counted from SYS_KERNEL
  U64i bad;             //The number that goes with an error
  // The firmware's memory map as GetMemoryMap gave it last.
  U64i map,map_cap;     //The buffer and its size
  U64i map_size,map_stride,map_key;
  U64i tables;          //Our own page tables, 0 until built
  CLdrCalls *calls;
  // What LdrMapBuild made of it.
  U64i ranges;          //After joining, before fitting the kernel's table
  U64i low_top;         //End of the free memory from 1 MB up, at most 16 MB
  U64i map_lost;        //Entries of the map after the first 256 ranges
  U64i map_cut;         //Usable ranges the kernel's table had no room for
  CLdrE820 range[LDR_RANGES];
  U64i log_len;
  // Changed by the timer's callback: 1 while the picture hides the text.
  U64i covered;
  U64i quiet;           //1: text goes in the log only (choosing the video mode)
  U64i ticks;           //Tenths of a second the picture has been there
  U64i want_scaled,want_trial;
  U64i video_forced;    //Menu 4 or 5: ignore \VIDEO.TXT
  U32i want_w,want_h;   //Size asked for, 0 if none
  CLdrEfiInfo inf;
  U8 log[LDR_LOG_SIZE];
  EFI_HANDLE volume;
  // Three page-aligned sectors including alignment slack. Reuse for path.
  U8 slot_buf[16384];
  // The screen's own size, see LdrOwn.HC.
  U64i own_ok;          //Number 1 in the menu: it may be used
  U64i want_own;        //Nobody has chosen a size
  U64i own_edid;        //It comes from the monitor, not from the firmware
  U64i own_w,own_h;     //0 if not known
  U64i draw_div;        //Draw at the size asked for, divided by this. 0: as it is
  // \STARTUP.TXT, see LdrStartRead.
  U64i start_keep,start_dog,start_text;
  // The partition the loader is on: its own number in the GPT. part_ok: there is one.
  U64i part_ok;
  U8 part[16];
  U64i part_at;         //Where its disk is, see PathPlace
};
#define EFI_BSS_SIZE    sizeof(CLdr)

asm {
        ALIGN   8,0
LDR_SLOT::
        DU64    EFI_BSS;
}

U0 LdrFill(U8 *d,U64i val,U64i n)
{
  while (n) {
    *d++=val;
    n--;
  }
}

U0 LdrCopy(U8 *d,U8 *s,U64i n)
{//From the first byte up: areas may overlap only if D is below S.
  while (n) {
    *d=*s;
    d++;
    s++;
    n--;
  }
}
