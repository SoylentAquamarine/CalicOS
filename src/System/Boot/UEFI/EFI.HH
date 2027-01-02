// Firmware interface for EfiCompile projects: only what the CalicOS loader
// uses, from tools/uefi/efi.h and loader.c. Do not mix with KernelA/B/C.HH.
// Calico C classes have no hidden padding, so every gap is a named pad
// field. LayoutCheck.HC asserts all sizes and offsets during the compile.
// A wrong slot would call some other firmware routine.
//
// The aliases are #defines. U16 and U64 keep their assembler meaning, so use
// CHAR16 or U16i, and UINTN or U64i.
#define CHAR16          U16i
#define UINTN           U64i
#define EFI_STATUS      U64i
#define EFI_HANDLE      U8 *
#define EFI_EVENT       U8 *

// Errors have bit 63 set.
#define EFI_SUCCESS             0
#define EFI_BUFFER_TOO_SMALL    0x8000000000000005
#define EFI_NOT_FOUND           0x800000000000000E
#define EFI_ABORTED             0x8000000000000015
// Memory types. 1 to 4: this program's and boot services' code and data.
#define EFI_LOADER_DATA         2
#define EFI_CONVENTIONAL_MEMORY 7
#define EFI_UNUSABLE_MEMORY     8
#define EFI_ACPI_RECLAIM_MEMORY 9
#define EFI_ACPI_NVS_MEMORY     10
#define EFI_MMIO                11
#define EFI_MMIO_PORTS          12
// How AllocatePages takes its address.
#define EFI_ALLOCATE_MAX        1 //All of it at or below
#define EFI_ALLOCATE_ADDRESS    2
#define EFI_FILE_READ           1

class CEfiGuid
{//Bytes in memory: a, b, c little endian, then d in source order.
  U32i a;
  U16i b,c;
  U8 d[8];
};

class CEfiTableHeader
{
  U64i Signature;
  U32i Revision,HeaderSize,CRC32,Reserved;
};

class CEfiInputKey
{
  U16i ScanCode;
  CHAR16 UnicodeChar;
};

class CEfiTextIn
{
  U8 *Reset;
  EFI_STATUS efiapi (*ReadKeyStroke)(CEfiTextIn *self,CEfiInputKey *key);
  EFI_EVENT WaitForKey;
};

class CEfiTextOut
{
  U8 *Reset;
  EFI_STATUS efiapi (*OutputString)(CEfiTextOut *self,CHAR16 *text);
  U8 *TestString,*QueryMode,*SetMode,*SetAttribute;
  EFI_STATUS efiapi (*ClearScreen)(CEfiTextOut *self);
};

class CEfiMemory
{//Step through a map by GetMemoryMap's stride, never by sizeof.
  U32i Type,pad;
  U64i PhysicalStart,VirtualStart,NumberOfPages,Attribute;
};

class CEfiBoot
{
  CEfiTableHeader Hdr;
  U8 *RaiseTPL,*RestoreTPL;
  EFI_STATUS efiapi (*AllocatePages)(UINTN type,UINTN mem_type,UINTN pages,
        U64i *addr);
  EFI_STATUS efiapi (*FreePages)(U64i addr,UINTN pages);
  EFI_STATUS efiapi (*GetMemoryMap)(UINTN *size,CEfiMemory *map,UINTN *key,
        UINTN *stride,U32i *version);
  EFI_STATUS efiapi (*AllocatePool)(UINTN mem_type,UINTN size,U8 **buf);
  EFI_STATUS efiapi (*FreePool)(U8 *buf);
  EFI_STATUS efiapi (*CreateEvent)(U32i type,UINTN tpl,
        U0 efiapi (*notify)(EFI_EVENT event,U8 *context),U8 *context,
        EFI_EVENT *event);
  EFI_STATUS efiapi (*SetTimer)(EFI_EVENT event,U32i type,U64i time);
  U8 *WaitForEvent,*SignalEvent;
  EFI_STATUS efiapi (*CloseEvent)(EFI_EVENT event);
  U8 *CheckEvent,*InstallProtocolInterface,*ReinstallProtocolInterface,
        *UninstallProtocolInterface;
  EFI_STATUS efiapi (*HandleProtocol)(EFI_HANDLE handle,CEfiGuid *guid,
        U8 **interface);
  U8 *Reserved,*RegisterProtocolNotify,*LocateHandle;
  EFI_STATUS efiapi (*LocateDevicePath)(CEfiGuid *protocol,U8 **path,
        EFI_HANDLE *device);
  U8 *InstallConfigurationTable;
  EFI_STATUS efiapi (*LoadImage)(U64i policy,EFI_HANDLE parent,U8 *path,
        U8 *source,UINTN size,EFI_HANDLE *image);
  EFI_STATUS efiapi (*StartImage)(EFI_HANDLE image,UINTN *size,CHAR16 **data);
  U8 *Exit;
  EFI_STATUS efiapi (*UnloadImage)(EFI_HANDLE image);
  EFI_STATUS efiapi (*ExitBootServices)(EFI_HANDLE image,UINTN key);
  U8 *GetNextMonotonicCount;
  EFI_STATUS efiapi (*Stall)(UINTN microseconds);
  EFI_STATUS efiapi (*SetWatchdogTimer)(UINTN seconds,U64i code,UINTN size,
        CHAR16 *text);
  U8 *ConnectController,*DisconnectController,*OpenProtocol,*CloseProtocol,
        *OpenProtocolInformation,*ProtocolsPerHandle;
  EFI_STATUS efiapi (*LocateHandleBuffer)(UINTN how,CEfiGuid *guid,
        U8 *key,UINTN *count,EFI_HANDLE **handles);
  EFI_STATUS efiapi (*LocateProtocol)(CEfiGuid *guid,U8 *registration,
        U8 **interface);
};

class CEfiRuntime
{//GetVariable and SetVariable are pointers 9 and 11 counted from the table.
  CEfiTableHeader Hdr;
  U8 *GetTime,*SetTime,*GetWakeupTime,*SetWakeupTime,*SetVirtualAddressMap,
        *ConvertPointer;
  EFI_STATUS efiapi (*GetVariable)(CHAR16 *name,CEfiGuid *vendor,
        U32i *attr,UINTN *size,U8 *data);
  EFI_STATUS efiapi (*GetNextVariableName)(UINTN *size,CHAR16 *name,
        CEfiGuid *vendor);
  EFI_STATUS efiapi (*SetVariable)(CHAR16 *name,CEfiGuid *vendor,
        U32i attr,UINTN size,U8 *data);
  U8 *GetNextHighMonotonicCount;
  EFI_STATUS efiapi (*ResetSystem)(U32i type,EFI_STATUS status,UINTN size,
        U8 *data);
};

class CEfiSystem
{
  CEfiTableHeader Hdr;
  CHAR16 *FirmwareVendor;
  U32i FirmwareRevision,pad;
  EFI_HANDLE ConsoleInHandle;
  CEfiTextIn *ConIn;
  EFI_HANDLE ConsoleOutHandle;
  CEfiTextOut *ConOut;
  EFI_HANDLE StandardErrorHandle;
  U8 *StdErr;
  CEfiRuntime *RuntimeServices;
  CEfiBoot *BootServices;
  UINTN NumberOfTableEntries;
  U8 *ConfigurationTable;
};

class CEfiLoadedImage
{
  U32i Revision,pad1;
  EFI_HANDLE ParentHandle;
  CEfiSystem *SystemTable;
  EFI_HANDLE DeviceHandle;
  U8 *FilePath,*Reserved;
  U32i LoadOptionsSize,pad2;
  U8 *LoadOptions,*ImageBase;
  U64i ImageSize;
};

class CEfiFile
{
  U64i Revision;
  EFI_STATUS efiapi (*Open)(CEfiFile *self,CEfiFile **file,CHAR16 *name,
        U64i mode,U64i attr);
  EFI_STATUS efiapi (*Close)(CEfiFile *self);
  EFI_STATUS efiapi (*Delete)(CEfiFile *self);
  EFI_STATUS efiapi (*Read)(CEfiFile *self,UINTN *size,U8 *buf);
  EFI_STATUS efiapi (*Write)(CEfiFile *self,UINTN *size,U8 *buf);
  U8 *GetPosition,*SetPosition;
  EFI_STATUS efiapi (*GetInfo)(CEfiFile *self,CEfiGuid *type,UINTN *size,
        U8 *buf);
};

class CEfiFileSystem
{
  U64i Revision;
  EFI_STATUS efiapi (*OpenVolume)(CEfiFileSystem *self,CEfiFile **root);
};

class CEfiFileInfo
{//The UTF-16 file name follows.
  U64i Size,FileSize,PhysicalSize;
  U8 times[48];
  U64i Attribute;
};

class CEfiGopInfo
{
  U32i Version,HorizontalResolution,VerticalResolution,PixelFormat,
        RedMask,GreenMask,BlueMask,ReservedMask,PixelsPerScanLine;
};

class CEfiGopMode
{
  U32i MaxMode,Mode;
  CEfiGopInfo *Info;
  UINTN SizeOfInfo;
  U64i FrameBufferBase;
  UINTN FrameBufferSize;
};

class CEfiGop
{
  EFI_STATUS efiapi (*QueryMode)(CEfiGop *self,U32i mode,UINTN *size,
        CEfiGopInfo **info);
  EFI_STATUS efiapi (*SetMode)(CEfiGop *self,U32i mode);
  U8 *Blt;
  CEfiGopMode *Mode;
};

class CEfiBlockMedia
{//The rest is unused.
  U32i MediaId;
  U8 RemovableMedia;
};

class CEfiBlockIo
{
  U64i Revision;
  CEfiBlockMedia *Media;
};

// Full views for raw disk access. Keep the short views above for the
// C loader layout checks and callers that only ask about removable media.
class CEfiDiskMedia:CEfiBlockMedia
{
  U8 MediaPresent,LogicalPartition,ReadOnly,WriteCaching,pad[3];
  U32i BlockSize,IoAlign,pad2;
  U64i LastBlock;
};

class CEfiDiskIo:CEfiBlockIo
{
  EFI_STATUS efiapi (*Reset)(CEfiDiskIo *self,U8 extended);
  EFI_STATUS efiapi (*ReadBlocks)(CEfiDiskIo *self,U32i id,U64i lba,
        UINTN size,U8 *buf);
  EFI_STATUS efiapi (*WriteBlocks)(CEfiDiskIo *self,U32i id,U64i lba,
        UINTN size,U8 *buf);
  EFI_STATUS efiapi (*FlushBlocks)(CEfiDiskIo *self);
};

U0 EfiBlockLayout()
{
  #assert offset(CEfiDiskMedia.BlockSize)==12;
  #assert offset(CEfiDiskMedia.IoAlign)==16;
  #assert offset(CEfiDiskMedia.LastBlock)==24;
  #assert offset(CEfiDiskIo.Reset)==16;
  #assert offset(CEfiDiskIo.ReadBlocks)==24;
  #assert offset(CEfiDiskIo.WriteBlocks)==32;
  #assert offset(CEfiDiskIo.FlushBlocks)==40;
}

class CEfiConsoleControl
{//Apple EFI 1.10 only.
  U8 *GetMode;
  EFI_STATUS efiapi (*SetMode)(CEfiConsoleControl *self,UINTN mode);
  U8 *LockStdIn;
};

class CEfiKeyData
{
  CEfiInputKey key;
  U32i shift;
  U8 toggle,pad[3];
};

class CEfiTextInEx
{//Starts with these two slots, the rest is unused.
  U8 *reset;
  EFI_STATUS efiapi (*read)(CEfiTextInEx *self,CEfiKeyData *key);
};

// Records the loader leaves for the kernel. Packed: not firmware layouts.
class CLdrE820
{
  U64i base,len;
  U32i type;
};

class CLdrEfiInfo
{
  U32i sig,mode;
  U64i fb;
  U32i width,height,pitch,format,draw_w,draw_h;
};

class CLdrGdtr
{
  U16i lim;
  U64i base;
};

// GUIDs, 16 bytes each. Defined before the functions, as Calico C cannot
// use a label that comes later. So they are in .text, which is readable.
asm {
        ALIGN   8,0
EFI_GUID_LOADED_IMAGE::
        DU32    0x5B1B31A1;
        DU16    0x9562,0x11D2;
        DU8     0x8E,0x3F,0x00,0xA0,0xC9,0x69,0x72,0x3B;
EFI_GUID_SIMPLE_FS::
        DU32    0x964E5B22;
        DU16    0x6459,0x11D2;
        DU8     0x8E,0x39,0x00,0xA0,0xC9,0x69,0x72,0x3B;
EFI_GUID_FILE_INFO::
        DU32    0x09576E92;
        DU16    0x6D3F,0x11D2;
        DU8     0x8E,0x39,0x00,0xA0,0xC9,0x69,0x72,0x3B;
EFI_GUID_GOP::
        DU32    0x9042A9DE;
        DU16    0x23DC,0x4A38;
        DU8     0x96,0xFB,0x7A,0xDE,0xD0,0x80,0x51,0x6A;
EFI_GUID_CONSOLE_CONTROL::
        DU32    0xF42F7782;
        DU16    0x012E,0x4C12;
        DU8     0x99,0x56,0x49,0xF9,0x43,0x04,0xF7,0x21;
EFI_GUID_TEXT_IN_EX::
        DU32    0xDD9E7534;
        DU16    0x7762,0x4698;
        DU8     0x8C,0x14,0xF5,0x85,0x17,0xA6,0x25,0xAA;
EFI_GUID_DEVICE_PATH::
        DU32    0x09576E91;
        DU16    0x6D3F,0x11D2;
        DU8     0x8E,0x39,0x00,0xA0,0xC9,0x69,0x72,0x3B;
EFI_GUID_APPLE_BOOT::
        DU32    0x7C436110;
        DU16    0xAB2A,0x4BBB;
        DU8     0xA8,0x80,0xFE,0x41,0x99,0x5C,0x9F,0x82;
EFI_GUID_GLOBAL_VARIABLE::
        DU32    0x8BE4DF61;
        DU16    0x93CA,0x11D2;
        DU8     0xAA,0x0D,0x00,0xE0,0x98,0x03,0x2B,0x8C;
EFI_GUID_BLOCK_IO::
        DU32    0x964E5B21;
        DU16    0x6459,0x11D2;
        DU8     0x8E,0x39,0x00,0xA0,0xC9,0x69,0x72,0x3B;
}
