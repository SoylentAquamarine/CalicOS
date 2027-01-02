// Stands for another system in tools/tests/next_vm.py. Made with -DSETUP it writes the firmware's boot list for the
// test and switches off. Otherwise it says on the serial port which of its copies ran; then, by its file's name,
// it goes back to who started it ("BACK"), or waits for the test to end it.
#include "../../uefi/efi.h"
typedef struct { UINT8 type, sub, lo, hi; } NODE;
static EFI_GUID Loaded = {0x5B1B31A1, 0x9562, 0x11d2, {0x8E, 0x3F, 0, 0xA0, 0xC9, 0x69, 0x72, 0x3B}};
static EFI_GUID Path = {0x09576e91, 0x6d3f, 0x11d2, {0x8e, 0x39, 0, 0xa0, 0xc9, 0x69, 0x72, 0x3b}};
static EFI_GUID Fs = {0x964e5b22, 0x6459, 0x11d2, {0x8e, 0x39, 0, 0xa0, 0xc9, 0x69, 0x72, 0x3b}};
static EFI_GUID Global = {0x8BE4DF61, 0x93CA, 0x11d2, {0xAA, 0x0D, 0, 0xE0, 0x98, 0x03, 0x2B, 0x8C}};
typedef EFI_STATUS(EFIAPI *HANDLES)(UINTN, EFI_GUID *, void *, UINTN *, EFI_HANDLE **);
typedef EFI_STATUS(EFIAPI *SETVAR)(CHAR16 *, EFI_GUID *, UINT32, UINTN, void *);
typedef EFI_STATUS(EFIAPI *CONNECT)(EFI_HANDLE, void *, void *, UINT8);
typedef EFI_STATUS(EFIAPI *RESET)(UINT32, EFI_STATUS, UINTN, void *);

static void out(const char *s) {
  for (; *s; s++) {
    UINT8 st;
    do __asm__ volatile("inb %w1,%b0" : "=a"(st) : "Nd"(0x3FD)); while (!(st & 0x20));
    __asm__ volatile("outb %b0,%w1" : : "a"(*s), "Nd"(0x3F8));
  }
}
static UINTN len(NODE *n) { return n->lo | n->hi << 8; }
static void copy(UINT8 *d, const void *s, UINTN n) { while (n--) { *d++ = *(const UINT8 *)s; s = (const UINT8 *)s + 1; } }

#ifdef SLOW
// A firmware that takes 20 ms for each variable's name, and then CalicOS's own loader
typedef EFI_STATUS(EFIAPI *NEXTNAME)(UINTN *, CHAR16 *, EFI_GUID *);
static EFI_SYSTEM_TABLE *ST;
static NEXTNAME real;
static EFI_STATUS EFIAPI slow(UINTN *n, CHAR16 *name, EFI_GUID *g) { ST->BootServices->Stall(20000); return real(n, name, g); }
#endif
#ifdef SETUP
static EFI_SYSTEM_TABLE *ST;
static void entry(const CHAR16 *num, const CHAR16 *name, UINT32 attr, void *path, UINTN n, const CHAR16 *file) {
  static UINT8 b[1024];
  UINTN at = 6, k = 0, p;
  CHAR16 var[9] = u"Boot";
  for (k = 0; k < 4; k++) var[4 + k] = num[k];
  var[8] = 0;
  copy(b, &attr, 4);
  do { copy(b + at, name, 2); at += 2; } while (*name++);
  p = at;
  copy(b + at, path, n); at += n;
  if (file) {
    for (k = 0; file[k]; k++);
    k = 2 * k + 2;
    b[at] = 4; b[at + 1] = 4; b[at + 2] = k + 4; b[at + 3] = 0;
    copy(b + at + 4, file, k); at += 4 + k;
  }
  b[at] = 0x7F; b[at + 1] = 0xFF; b[at + 2] = 4; b[at + 3] = 0; at += 4;
  b[4] = at - p; b[5] = (at - p) >> 8;
  if (num[3] == '9') {  // Something behind the path: the file's arguments
    for (k = 0; k < 300; k++) { b[at++] = "root=/dev/x and more, "[k % 22]; b[at++] = 0; }
    b[at++] = '!'; b[at++] = 0; b[at++] = 0; b[at++] = 0;
  }
  if (num[3] == 'A') { b[p + 2] = 0x44; b[p + 3] = 2; }  // The first piece says it is 580 bytes long
  if (((SETVAR *)ST->RuntimeServices)[3 + 8](var, &Global, 7, at, b)) out("SETUP: not saved\n");
}
#endif

EFI_STATUS EFIAPI efi_main(EFI_HANDLE image, EFI_SYSTEM_TABLE *st) {
  EFI_BOOT_SERVICES *bs = st->BootServices;
#ifdef SLOW
  EFI_LOADED_IMAGE_PROTOCOL *me;
  EFI_HANDLE child = 0;
  static UINT8 path[1024];
  NODE *q;
  UINTN at = 0;
  static const CHAR16 file[] = u"\\EFI\\BOOT\\REAL.EFI";
  ST = st;
  real = ((NEXTNAME *)st->RuntimeServices)[3 + 7];
  ((NEXTNAME *)st->RuntimeServices)[3 + 7] = slow;
  bs->HandleProtocol(image, &Loaded, (void **)&me);
  bs->HandleProtocol(me->DeviceHandle, &Path, (void **)&q);
  for (; q->type != 0x7F; q = (NODE *)((UINT8 *)q + len(q))) { copy(path + at, q, len(q)); at += len(q); }
  path[at] = 4; path[at + 1] = 4; path[at + 2] = 4 + sizeof file; copy(path + at + 4, file, sizeof file); at += 4 + sizeof file;
  path[at] = 0x7F; path[at + 1] = 0xFF; path[at + 2] = 4;
  out("SLOW\n");
  ((EFI_STATUS(EFIAPI *)(UINTN, EFI_HANDLE, void *, void *, UINTN, EFI_HANDLE *))bs->LoadImage)(0, image, path, 0, 0, &child);
  ((EFI_STATUS(EFIAPI *)(EFI_HANDLE, void *, void *))bs->StartImage)(child, 0, 0);
#elif defined SETUP
  EFI_HANDLE *list;
  UINTN n = 0, i;
  ST = st;
  ((HANDLES)bs->LocateHandleBuffer)(0, 0, 0, &n, &list);  // Started by -kernel, the disks aren't open yet
  for (i = 0; i < n; i++) ((CONNECT)bs->ConnectController)(list[i], 0, 0, 1);
  n = 0;
  ((HANDLES)bs->LocateHandleBuffer)(2, &Fs, 0, &n, &list);
  for (i = 0; i < n; i++) {
    NODE *p, *hd = 0, *first;
    UINT32 *start;
    bs->HandleProtocol(list[i], &Path, (void **)&p);
    for (first = p; p->type != 0x7F; p = (NODE *)((UINT8 *)p + len(p))) if (p->type == 4 && p->sub == 1) hd = p;
    if (!hd) continue;
    start = (UINT32 *)((UINT8 *)hd + 8);
    if (*start == 54687744) {          // The HP's EFI partition
      entry(u"00A0", u"Other system", 1, hd, len(hd), u"\\EFI\\OTHER\\OTHER.EFI");
      entry(u"00A1", u"Comes back", 1, hd, len(hd), u"\\EFI\\OTHER\\BACK.EFI");
      entry(u"00A2", u"No file", 1, hd, len(hd), u"\\EFI\\OTHER\\NONE.EFI");
      entry(u"00A3", u"Twin", 1, hd, len(hd), u"\\EFI\\OTHER\\OTHER.EFI");
      entry(u"00A4", u"Twin", 1, hd, len(hd), u"\\EFI\\OTHER\\OTHER.EFI");
      entry(u"00A5", u"Switched off", 0, hd, len(hd), u"\\EFI\\OTHER\\OTHER.EFI");
      entry(u"00A7", u"$BK,1$ %s \x00E4\x263A", 1, hd, len(hd), u"\\EFI\\OTHER\\OTHER.EFI");
      *start += 1;
      entry(u"00A9", u"Arguments", 1, hd, len(hd), u"\\EFI\\OTHER\\BACK.EFI");
      entry(u"00AA", u"Damaged", 1, hd, len(hd), u"\\EFI\\OTHER\\OTHER.EFI");
      entry(u"00A8", u"No such disk", 1, hd, len(hd), u"\\EFI\\OTHER\\OTHER.EFI");
      *start -= 1;
    } else if (*start == 2048 && ((UINT8 *)hd)[41] == 2)  // The second disk, a GPT: no file in the path
      entry(u"00A6", u"Whole disk", 1, first, (UINT8 *)hd - (UINT8 *)first, 0);
  }
  out("SETUP done\n");
  ((RESET *)st->RuntimeServices)[3 + 10](2, 0, 0, 0);
#else
  EFI_LOADED_IMAGE_PROTOCOL *self;
  NODE *p;
  int back = 0;
  out("OTHER ran:");
  if (!bs->HandleProtocol(image, &Loaded, (void **)&self) && self->FilePath)
    for (p = self->FilePath; p->type != 0x7F; p = (NODE *)((UINT8 *)p + len(p)))
      if (p->type == 4 && p->sub == 4)
        for (CHAR16 *c = (CHAR16 *)(p + 1); *c; c++) {
          char t[2] = {(char)*c, 0};
          out(t);
          if (c[0] == 'B' && c[1] == 'A' && c[2] == 'C' && c[3] == 'K') back = 1;
        }
  out("\n");
  if (self->LoadOptionsSize && self->LoadOptions) {
    char t[2] = {0, 0};
    out("WITH ");
    for (UINTN i = 0; i + 1 < self->LoadOptionsSize && ((CHAR16 *)self->LoadOptions)[i]; i++) {
      t[0] = (char)((CHAR16 *)self->LoadOptions)[i];
      out(t);
    }
    out("\n");
  }
  if (back) return 0x8000000000000001ULL;
#endif
  for (;;) bs->Stall(1000000);
}
