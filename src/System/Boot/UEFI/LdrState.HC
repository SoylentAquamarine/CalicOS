// CalicOS loader, shared part: its variables and an assembler routine.
// Needs LdrKernel.HH.
// Calico C reference: tools/uefi/loader.c, which images still use.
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

class CLdr
{
  CEfiSystem *st;
  CEfiBoot *bs;
  CEfiRuntime *rt;
  EFI_HANDLE image;
  CEfiFile *root;       //Root of the loader's own volume, 0 until opened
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
};
#define EFI_BSS_SIZE    sizeof(CLdr)

asm {
        ALIGN   8,0
LDR_SLOT::
        DU64    EFI_BSS;
// Stop for good. Interrupts stay on, so the firmware's timer keeps running.
LDR_HALT:
        HLT
        JMP     LDR_HALT
        ALIGN   8,0
LDR_CALLS::
        DU64    LDR_HALT;
}

class CLdrCalls
{//An efiapi pointer takes no label, so assembler routines are called through
 //this:  CLdrCalls *calls=LDR_CALLS;
  U0 efiapi (*halt)();
};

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
