"""Build changed files for the disposable TempleStorage IDE clone only."""
import sys
from pathlib import Path
base=Path(sys.argv[1])/'Kernel'/'BlkDev'
out=Path(sys.argv[2])
out.mkdir(exist_ok=True)
def patch(name,*edits):
    f=name+'.HC'
    s=(base/f).read_bytes().decode('latin1')
    for old,new in edits:
        assert s.count(old)==1,(name,old)
        s=s.replace(old,new)
    (out/f).write_bytes(s.encode('latin1'))

patch('DskBlkDev',('Bool BlkDevLock(','''#define BDT_NVME 6
Bool BlkDevLock('''),('bd->type<BDT_TYPES_NUM','bd->type<=BDT_NVME'),
('if (Let2BlkDevType(first_drv_let)!=type)',"if (Let2BlkDevType(first_drv_let)!=type && !(first_drv_let=='L' && type==BDT_NVME))"),
('switch (bd->type) {','''switch (bd->type) {
      case BDT_NVME:
        if (!bd->RAM_dsk) throw('BlkDev');
        res=TRUE;
        break;'''))
patch('DskDrv',('blkdev_text_attr[BDT_TYPES_NUM]','blkdev_text_attr[BDT_TYPES_NUM+1]'),('LTRED,LTBLUE};','LTRED,LTBLUE,LTCYAN};'))
# Keep the existing kernel ABI. For type 6 the unused RAM disk field
# points to a resident transport callback owned by Adam.
def dispatch(write):
    return f"""case BDT_NVME:
          if (!bd->RAM_dsk || blk<0 || cnt>bd->max_blk+1 || blk>bd->max_blk+1-cnt)
            throw('NvRange');
          nv_cb=bd->RAM_dsk;
          if (!(*nv_cb)(buf,blk,cnt,{write}))
            throw('NvIO');
          break;
        case BDT_RAM:"""
s=(base/'DskBlk.HC').read_text(encoding='latin1')
assert s.count('case BDT_RAM:')==2 and s.count('Bool res=TRUE,unlock;')==2
s=s.replace('Bool res=TRUE,unlock;', 'Bool res=TRUE,unlock;\n  Bool (*nv_cb)(U8 *buf,I64 blk,I64 cnt,Bool wr);')
a,b,c=s.split('case BDT_RAM:')
(out/'DskBlk.HC').write_text(a+dispatch('FALSE')+b+dispatch('TRUE')+c,encoding='latin1')
patch('DskFmt',('case BDT_ATA:',"case BDT_NVME: return type==FSt_FAT32;\n    case BDT_ATA:"),('if (dv->bd->type==BDT_ATA)', 'if (dv->bd->type==BDT_ATA || dv->bd->type==BDT_NVME)'))
patch('MakeBlkDev',('#include "DskAddDev"','#include "SysLog"\n#include "DskNVMe"\n#include "DskUsb"\n#include "DskAhci"\n#include "DskAddDev"'))
patch('DskAddDev',('U0 BlkDevsInitAll()','''U0 AtaMoveOff()
{//Loaded from SATA or NVMe: the build's kernel config mounted an IDE disk as C:, which is
//ours (seen in VirtualBox with a disk on its IDE controller). Give such disks I: on instead.
  I64 i,base0,base1,unit;
  CBlkDev *bd,*nb;
  for (i=0;i<BLKDEVS_NUM;i++) {
    bd=&blkdev.blkdevs[i];
    if (bd->bd_signature==BD_SIGNATURE_VAL && bd->type==BDT_ATA && bd->first_drv_let<'I') {
      base0=bd->base0;
      base1=bd->base1;
      unit=bd->unit;
      BlkDevDel(bd);
      nb=BlkDevNextFreeSlot('I',BDT_ATA);
      nb->base0=base0;
      nb->base1=base1;
      nb->unit=unit;
      BlkDevAdd(nb,,FALSE,FALSE);
    }
  }
}

U0 BlkDevsInitAll()'''),('''    StreamPrint("#exe {Option(OPTf_WARN_PAREN,ON);}");
  };''','''    StreamPrint("#exe {Option(OPTf_WARN_PAREN,ON);}");
  };
  if ((BootOnSata || BootOnNVMe) && sys_boot_blk!=3)
    AtaMoveOff;
  if (BootOnSata && sys_boot_blk!=3) {
    ahci_let0='C'; //We were loaded from a SATA disk: it is C, the stick comes after
    AhciMountAll;
  }
  if (BootOnNVMe && sys_boot_blk!=3)
    NVKMountAll; //We were loaded from the NVMe: it is C, the stick comes after
  UsbMountAll; //Otherwise the stick we booted from takes C and D
  if (sys_boot_blk!=3 && !BootOnNVMe)
    NVKMountAll;
  if (sys_boot_blk!=3)
    AhciMountAll; //SATA disks: letters from L up'''))
import os
DIAG=os.environ.get('DIAG')=='1'
CALICOS_VER='0.1.0'	# CalicOS version (semver). Also calicos_ver in the kernel, shown by About

# ---- Real-hardware boot fixes (always applied) ----
# Every boot stage and the kernel's 16-bit stack lived just under 640 KB
# (0x96A00-0x97000). On real PCs that is BIOS memory (EBDA), used by legacy USB
# emulation, so INT 13h reads of the kernel from a USB stick could go wrong.
# Move them into free conventional memory, check every kernel block read, retry,
# and reset the DAP count that some BIOSes zero after an error.
UP=base.parent.parent
def fix(rel,edits,name=None):
    t=(UP/rel).read_text(encoding='latin1')
    for old,new in edits:
        assert t.count(old)==1,(rel,old)
        t=t.replace(old,new)
    (out/(name or Path(rel).name)).write_text(t,encoding='latin1')
def lowloc(name,seg):
    return ('#define '+name+'\t((BOOT_RAM_LIMIT-\\\n\t\t\t\t(BOOT_STK_SIZE+MODULE_SIZE))>>4)',
            '#define '+name+'\t'+seg+' //Low memory, clear of the BIOS EBDA')
fix('Adam/Opt/Boot/BootMHD.HC',[lowloc('BOOT_HIGH_LOC_MHD','0x0060')])
fix('Adam/Opt/Boot/BootMHD2.HC',[lowloc('BOOT_HIGH_LOC_MHD2','0x0100'),
 ('BMHD2_PAGE:\t\tDU8\t0;\n','BMHD2_PAGE:\t\tDU8\t0;\nBMHD2_SEL:\t\tDU8\t0;\n'),
 # No key in 5 s (91 BIOS ticks) means 1. A Mac booting this disk through Boot Camp's BIOS
 # mode has no keyboard here, and the menu waited forever. The poll count is a backstop in
 # case the BIOS tick counter at 0000:046C does not run.
 ('BMHD2_GETCHAR:\n\tXOR\tAH,AH\n\tINT\t0x16\n',
  'BMHD2_GETCHAR:\n\tPUSH\tES\n\tXOR\tAX,AX\n\tMOV\tES,AX\n\tMOV\tDX,U16 ES:[0x46C]\n'
  '\tMOV\tECX,4000000\n@@01:\tMOV\tAH,1\n\tINT\t0x16\n\tJNZ\t@@03\n'
  '\tMOV\tAX,U16 ES:[0x46C]\n\tSUB\tAX,DX\n\tCMP\tAX,91\n\tJAE\t@@02\n'
  '\tDEC\tECX\n\tJNZ\t@@01\n@@02:\tMOV\tAL,\'1\'\n\tJMP\t@@04\n'
  '@@03:\tXOR\tAH,AH\n\tINT\t0x16\n@@04:\tPOP\tES\n'),
 ('\tAND\tEAX,7\n','\tAND\tEAX,7\n\tMOV\tU8 [BMHD2_SEL-BMHD2_START],AL\n'),
 # The menu digit rides in byte 0x41 (unused BPB byte) of the BootHD sector
 # just read, then in EBX to the kernel's sys_boot_blk. BIOS memory such as
 # 0000:04F0 is not safe on the HP.
 ('\tINT\t0x13\n\n\tPOP\tEBP\n','\tINT\t0x13\n\tMOV\tAX,U16 [BMHD2_DAP_BUF+2-BMHD2_START]\n\tMOV\tES,AX\n\tMOV\tAL,U8 [BMHD2_SEL-BMHD2_START]\n\tMOV\tU8 ES:[0x41],AL\n\n\tPOP\tEBP\n')])
fix('Adam/Opt/Boot/BootHD.HC',[lowloc('BOOT_HIGH_LOC_HD','0x0200'),
 ('BHD_BIOS_DRV_NUM: DU8\t0;\n','BHD_BIOS_DRV_NUM: DU8\t0;\nBHD_TRIES:\tDU8\t0;\n'),
 ('\tXOR\tEBX,EBX\n\tMOV\tEAX,BOOT_SRC_HARDDRV','\tXOR\tEBX,EBX\n\tMOV\tBL,U8 [0x41] //Boot menu choice, becomes sys_boot_blk\n\tMOV\tEAX,BOOT_SRC_HARDDRV'),
 ("""//READ BLK
	PUSH	ES	//Buf seg
	MOV	AX,ES
	MOV	U16 [BHD_DAP_BUF+2-BHD_START],AX //ES:0000
	MOV	SI,BHD_DAP-BHD_START //DS:SI=DAP
	MOV	AH,0x42
	MOV	DL,U8 [BHD_BIOS_DRV_NUM-BHD_START]
	INT	0x13

	POP	AX	//ES
""","""//READ BLK, checked, with retries
	MOV	U8 [BHD_TRIES-BHD_START],5
@@06:	PUSH	ES	//Buf seg
	MOV	AX,ES
	MOV	U16 [BHD_DAP_BUF+2-BHD_START],AX //ES:0000
	MOV	AX,1
	MOV	U16 [BHD_DAP+2-BHD_START],AX //Some BIOSes zero this on error
	MOV	SI,BHD_DAP-BHD_START //DS:SI=DAP
	MOV	AH,0x42
	MOV	DL,U8 [BHD_BIOS_DRV_NUM-BHD_START]
	INT	0x13
	POP	ES
	JNC	@@07
	XOR	AH,AH	//Reset the drive and try again
	MOV	DL,U8 [BHD_BIOS_DRV_NUM-BHD_START]
	INT	0x13
	DEC	U8 [BHD_TRIES-BHD_START]
	JNZ	@@06
	JMP	BHD_FAIL
@@07:	MOV	AX,ES
"""),
 ("""BHD_END::""","""BHD_FAIL: //Kernel read failed: steady low tone, halt.
	MOV	AL,0xB6
	OUT	0x43,AL
	XOR	AL,AL
	OUT	0x42,AL
	MOV	AL,0x10
	OUT	0x42,AL
	IN	AL,0x61
	OR	AL,3
	OUT	0x61,AL
@@20:	HLT
	JMP	@@20
BHD_END::""")])
fix('Adam/Opt/Boot/BootMHDIns.HC',[(r"""      j=0;
      if (FileFind(BOOT_DIR_OLDMBR_BIN_C,&de,FUF_JUST_FILES)) {
	Free(de.full_name);
	*_q++=Clus2Blk(dv,de.clus);
	CatPrint(menu_ptr,"0. Old Boot Record\n\r");
	j++;
      }

      ptr=buf;
      while (ch=*ptr++) {
	if ((p1=Let2Drv(ch,FALSE)) && (bd1=p1->bd) && bd1==bd) {
	  *_q=p1->drv_offset;
	  "Drive %C:%16X\n",Drv2Let(p1),*_q;
	  CatPrint(menu_ptr,"%d. Drive %C\n\r",j++,Drv2Let(p1));
	  _q++;
	}
      }
      CatPrint(menu_ptr,"\n\rSelection:");""",r"""      //1 and 2 boot C (desktop, command line), 3 boots D (safe mode kernel).
      //BootMHD2 passes the digit to the kernel as sys_boot_blk.
      _q[1]=Let2Drv('C')->drv_offset;
      _q[2]=_q[1];
      _q[3]=Let2Drv('D')->drv_offset;
      CatPrint(menu_ptr,"1. Standard desktop\n\r2. Command line\n\r"
	    "3. Safe mode\n\r\n\rSelection (1 in 5 s):");""")])
# Upstream bug: the top of mapped space is only rounded when 1 GB pages are used
# (that code is commented out), so with 2 MB pages and an E820 map that does not
# end on a 2 MB boundary (HP: 0x25F340000) the uncached alias, placed just below
# the top, is misaligned and every uncached access (VGA, HPET, LAPIC, xHCI,
# NVMe) lands 1.25 MB off. Always round up to 1 GB.
# Ring 3, step 1 (docs/PROTECTION.md): no page is open to ring 3 any more. TempleOS marked every
# 2 MB page with the user bit (bit 2: 0x87), so a ring 3 program could read and change everything.
# Now 0x83: present, writable, 2 MB, ring 0 only. Ring 3 programs get their own pages (step 2).
fix('Kernel/Mem/PageTables.HC',[
 ('\tBT\tU32 [MEM_PAGE_SIZE],30 //Round-up to 1Gig boundary?\n\tJNC\t@@10\n\tADD\tEAX,0x3FFFFFFF\n',
  '//Always round up to 1Gig: the uncached alias below the top must be page aligned.\n\tADD\tEAX,0x3FFFFFFF\n'),
 ('\tMOV\tEAX,0x87 //bit 7 is page size (2Meg)\n','\tMOV\tEAX,0x83 //bit 7 is page size (2Meg). CalicOS: no user bit (bit 2)\n'),
 ('@@30:\tMOV\tEAX,0x87 //bit 7 is page size (1Gig)\n','@@30:\tMOV\tEAX,0x83 //bit 7 is page size (1Gig). CalicOS: no user bit (bit 2)\n')])
# The uncached alias of the lowest 4 GB (device registers) had the user bit too: 0x197 -> 0x193.
fix('Kernel/Mem/MemPhysical.HC',[
 ('    *pte=0x197+a-dev.uncached_alias;\n','    *pte=0x193+a-dev.uncached_alias; //CalicOS: no user bit (bit 2)\n')])
# GetMsg waited by calling Yield over and over, so a task waiting for a click (the desktop) kept
# its processor at 100% for ever: heat and fan noise on the real machines. Now it sleeps until a
# message comes, as GetChar already does (TaskMsg clears the flag when one is posted).
fix('Kernel/SerialDev/Message.HC',[
 ('  while (!(res=ScanMsg(_arg1,_arg2,mask,task))) {\n    LBts(&task->task_flags,TASKf_IDLE);\n    Yield;\n',
  '  while (!(res=ScanMsg(_arg1,_arg2,mask,task))) {\n    LBts(&task->task_flags,TASKf_IDLE);\n    LBts(&task->task_flags,TASKf_AWAITING_MSG); //CalicOS: sleep until a message\n    Yield;\n')])
fix('Kernel/SerialDev/Mouse.HC',[
 ('U0 KbdMsHndlr(Bool poll_kbd,Bool poll_ms)\n{\n','U0 (*usb_poll_fp)()=NULL; //Set by DskUsb\nU0 KbdMsHndlr(Bool poll_kbd,Bool poll_ms)\n{\n  if (usb_poll_fp) (*usb_poll_fp)();\n'),
 ('    if (poll_kbd)\n','    if (poll_kbd && InU8(KBD_CTRL)!=0xFF) //No 8042 once USB is ours\n'),
 # MsHardRst always reports success, so with no 8042 (status reads 0xFF)
 # this loop spun forever with interrupts off.
 ('    if (poll_ms && ms_hard.installed && !ms_hard.irqs_working) {\n',
  '    if (poll_ms && ms_hard.installed && !ms_hard.irqs_working &&\n\t  InU8(KBD_CTRL)!=0xFF) {\n')])
# Video, part 1 of docs/VIDEO.md: the display driver sits in kernel/GrDisp.HC
# (UEFI framebuffer and VGA). The palette and the screen update go through disp_drv.
fix('Adam/Gr/MakeGr.HC',[('#include "GrPalette"','#include "GrDisp"\n#include "GrPalette"')])
(out/'GrDisp.HC').write_bytes((Path(__file__).parent/'GrDisp.HC').read_bytes())
fix('Adam/Gr/GrPalette.HC',[
 ('U0 GrPaletteIndicesSet()\n{','''U0 GrPaletteIndicesSet()
{
  if (disp_drv!=&disp_vga) return;'''),
 ('''public U0 GrPaletteColorSet(I64 color_num,CBGR48 bgr48)
{//VGA has 6-bits for blue, for green, and for red.
''','''public U0 GrPaletteColorSet(I64 color_num,CBGR48 bgr48)
{//VGA has 6-bits for blue, for green, and for red.
  if (disp_drv->pal_set) {
    (*disp_drv->pal_set)(color_num,bgr48);
    return;
  }
'''),
 ('''  CBGR48 res=0;
  if (!Bt(&sys_run_level,RLf_VGA)) return 0;''','''  CBGR48 res=0;
  if (disp_drv->pal_get) return (*disp_drv->pal_get)(color_num);
  if (!Bt(&sys_run_level,RLf_VGA)) return 0;''')])
fix('Adam/Gr/GrScrn.HC',[
 ('''    DCBlotColor4(gr.dc1->body,gr.dc2->body,gr.dc_cache->body,
	  gr.dc2->height*gr.dc2->width_internal>>3);
    GrUpdateVGAGraphics;''','''    (*disp_drv->update)();'''),
 ('U0 GrUpdateScrn()\n','''U0 DispVgaUpdate()
{//The VGA display driver: 16-colour planes, upstream code.
  DCBlotColor4(gr.dc1->body,gr.dc2->body,gr.dc_cache->body,
	gr.dc2->height*gr.dc2->width_internal>>3);
  GrUpdateVGAGraphics;
}
disp_vga.update=&DispVgaUpdate;

U0 GrUpdateScrn()\n'''),
 ('''      if (TaskValidate(task)) {
\tWinScrollNull(task,&saved_scroll);
\tDrawCtrls(task);''','''      if (win_frame_fp && task!=sys_winmgr_task && TaskValidate(task) &&
\t    !Bt(&task->display_flags,DISPLAYf_NO_BORDER))
\t(*win_frame_fp)(task);	//CalicOS standard window frame, kernel/WinFrame.HC
      if (TaskValidate(task)) {
\tWinScrollNull(task,&saved_scroll);
\tDrawCtrls(task);''')])
# CalicOS standard window frame (kernel/WinFrame.HC): the z-buffer gives each bordered window
# wf_top rows above its text and wf_bot below, and the window manager uses them.
fix('Adam/Gr/GrInitB.HC',[
 ('U0 WinZBufFill(CTask *task)\n','''I64 wf_top=0,wf_bot=0;	//CalicOS: rows of window frame above and below (kernel/WinFrame.HC)
U0 (*win_frame_fp)(CTask *task)=NULL;
U0 WinZBufFill(CTask *task)\n'''),
 ('''    if (task->win_top-1>0)
      t=task->win_top-1;''','''    if (task->win_top-MaxI64(wf_top,1)>0)
      t=task->win_top-MaxI64(wf_top,1);'''),
 ('''    if (task->win_bottom+1<TEXT_ROWS)
      b=task->win_bottom+1;''','''    if (task->win_bottom+MaxI64(wf_bot,1)<TEXT_ROWS)
      b=task->win_bottom+MaxI64(wf_bot,1);''')])
# A document whose picture is missing: TempleOS printed "Bin Not Found" straight onto the screen
# with interrupts off for 3 s each time, which froze the mouse and everything else (the Music
# shortcut did it over and over). Say it in the system log instead, naming the document.
fix('Adam/DolDoc/DocBin.HC',[
 ('U0 DocBinsValidate(CDoc *doc)\n','''extern U0 SysLog(U8 *fmt,...);
I64 doc_bins_lost=0;
U0 DocBinsValidate(CDoc *doc)\n'''),
 ('\tRawPrint(3000,"Bin Not Found");','''\tif (++doc_bins_lost<=20)	//CalicOS: to the system log, not over the screen
\t  SysLog("Picture %d not found in %s\\n",doc_e->bin_num,doc->filename.name);
\telse if (doc_bins_lost==21)
\t  SysLog("More missing pictures not logged\\n");''')])
fix('Adam/Ctrls/CtrlsA.HC',[
 ('#define VIEWANGLES_SPACING','wf_scroll_init_fp=&WinScrollsInit;	//CalicOS: scroll bars on framed windows\n#define VIEWANGLES_SPACING')])
wf=(Path(__file__).parent/'WinFrame.HC').read_text(encoding='latin1')
fix('Adam/WinMgr.HC',[
 ('Bool WinKeyNavMenu()\n','I64 wf_h;\n'+wf+'\nBool WinKeyNavMenu()\n'),
 ('if (WinInside(ms.pos.x,ms.pos.y,task,FONT_WIDTH)) {','if (WinFrameInside(ms.pos.x,ms.pos.y,task)) {'),
 ('''if (old_ms.lb && !ms.lb) {
\t  if (ms.pos_text.y==task->win_top-1) {''','''if (old_ms.lb && !ms.lb && WinFramed(task)) {
\t  if (WinFrameClick(task,WinFrameHit(task,ms.pos.x,ms.pos.y))) {
\t    old_ms.lb=FALSE;
\t    goto wmt_start;
\t  }
\t} else if (old_ms.lb && !ms.lb) {
\t  if (ms.pos_text.y==task->win_top-1) {'''),
 ('''if (ms.lb && !old_ms.lb) {
\t  if (task->win_top==ms.pos_text.y+1 &&''','''if (ms.lb && !old_ms.lb && WinFramed(task)) {
\t  if (wf_h=WinFrameHit(task,ms.pos.x,ms.pos.y)) {
\t    old_ms.lb=WinFrameDrag(task,wf_h);
\t    goto wmt_start;
\t  }
\t} else if (ms.lb && !old_ms.lb) {
\t  if (task->win_top==ms.pos_text.y+1 &&''')])
# UEFI: boot messages and the debugger draw 1-bit text into
# text.raw_scrn_image and the VGA planes; mirror each cell into the UEFI
# framebuffer so crash screens can be read without VGA.
fix('Kernel/Display.HC',[
 ('U0 RawPutChar(I64 ch)\n{','''U8 *raw_efi_fb=NULL;
I64 raw_efi_state=0,raw_efi_pitch=0,raw_efi_s=1,raw_efi_x0=0,raw_efi_y0=0;

Bool RawEfiInit()
{//Find the framebuffer the UEFI loader left after the E820 table.
  U32 *f;
  I64 w,h,sy;
  if (raw_efi_state) return raw_efi_state==1;
  if (!dev.uncached_alias) return FALSE;
  raw_efi_state=2;
  f=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	46*sizeof(CMemE820);
  if (f[0]!='TEFI') return FALSE;
  w=f[4]; h=f[5]; raw_efi_pitch=f[6]*4;
  if (w<GR_WIDTH || h<GR_HEIGHT || f[3] || f[2]+raw_efi_pitch*h>0x100000000)
    return FALSE;
  raw_efi_s=w/GR_WIDTH;
  sy=h/GR_HEIGHT;
  if (sy<raw_efi_s) raw_efi_s=sy;
  raw_efi_x0=(w-GR_WIDTH*raw_efi_s)/2;
  raw_efi_y0=(h-GR_HEIGHT*raw_efi_s)/2;
  raw_efi_fb=dev.uncached_alias+f[2];
  MemSetU32(raw_efi_fb,0,raw_efi_pitch/4*h);
  raw_efi_state=1;
  return TRUE;
}

U0 RawEfiCell(I64 row,I64 col)
{//One 8x8 cell of text.raw_scrn_image -> framebuffer, white on black.
  I64 i,k,j,m,b,s=raw_efi_s;
  U32 v,*p;
  U8 *src=text.raw_scrn_image+col+row*FONT_HEIGHT*(GR_WIDTH/8);
  for (i=0;i<FONT_HEIGHT;i++) {
    b=src[i*(GR_WIDTH/8)];
    for (k=0;k<8;k++) {
      if (b&(0x80>>k))
	v=0xFFFFFF;
      else
	v=0;
      for (j=0;j<s;j++) {
	p=raw_efi_fb+(raw_efi_y0+(row*FONT_HEIGHT+i)*s+j)*raw_efi_pitch+
	      (raw_efi_x0+(col*8+k)*s)*4;
	for (m=0;m<s;m++)
	  p[m]=v;
      }
    }
  }
}

U0 RawEfiAll()
{
  I64 r,c;
  for (r=0;r<GR_HEIGHT/FONT_HEIGHT;r++)
    for (c=0;c<GR_WIDTH/8;c++)
      RawEfiCell(r,c);
}

U0 RawPutChar(I64 ch)
{'''),
 ('''	MemCpy(text.vga_alias,text.raw_scrn_image,GR_WIDTH*GR_HEIGHT>>3);
	text.raw_col-=text.cols;''','''	MemCpy(text.vga_alias,text.raw_scrn_image,GR_WIDTH*GR_HEIGHT>>3);
	if (RawEfiInit) RawEfiAll;
	text.raw_col-=text.cols;'''),
 ('''	ptr1+=GR_WIDTH>>3;
      }
      POPFD''','''	ptr1+=GR_WIDTH>>3;
      }
      if (RawEfiInit) RawEfiCell(row,col);
      POPFD''')])
# PCI config space through ports 0xCF8/0xCFC (mechanism #1) instead of the
# PCI BIOS: UEFI boots have no BIOS32 service directory, and every PC since
# the 90s supports the ports.
t=(UP/'Kernel/PCIBIOS.HC').read_text(encoding='latin1')
a=t.index('U8 PCIReadU8(I64 bus,I64 dev,I64 fun,I64 rg)')
assert t.endswith('  return res;\n}\n') or t.rstrip().endswith('}')
t=t[:a]+'''U8 PCIReadU8(I64 bus,I64 dev,I64 fun,I64 rg)
{//Read U8 in PCI configspace at bus,dev,fun,reg.
  I64 res;
  PUSHFD
  CLI
  OutU32(0xCF8,0x80000000|bus<<16|dev<<11|fun<<8|rg&0xFC);
  res=InU8(0xCFC+rg&3);
  POPFD
  return res;
}

U16 PCIReadU16(I64 bus,I64 dev,I64 fun,I64 rg)
{//Read U16 in PCI configspace at bus,dev,fun,reg.
  I64 res;
  PUSHFD
  CLI
  OutU32(0xCF8,0x80000000|bus<<16|dev<<11|fun<<8|rg&0xFC);
  res=InU16(0xCFC+rg&2);
  POPFD
  return res;
}

U32 PCIReadU32(I64 bus,I64 dev,I64 fun,I64 rg)
{//Read U32 in PCI configspace at bus,dev,fun,reg.
  I64 res;
  PUSHFD
  CLI
  OutU32(0xCF8,0x80000000|bus<<16|dev<<11|fun<<8|rg&0xFC);
  res=InU32(0xCFC);
  POPFD
  return res;
}

U0 PCIWriteU8(I64 bus,I64 dev,I64 fun,I64 rg,I64 val)
{//Write U8 in PCI configspace at bus,dev,fun,reg.
  PUSHFD
  CLI
  OutU32(0xCF8,0x80000000|bus<<16|dev<<11|fun<<8|rg&0xFC);
  OutU8(0xCFC+rg&3,val);
  POPFD
}

U0 PCIWriteU16(I64 bus,I64 dev,I64 fun,I64 rg,I64 val)
{//Write U16 in PCI configspace at bus,dev,fun,reg.
  PUSHFD
  CLI
  OutU32(0xCF8,0x80000000|bus<<16|dev<<11|fun<<8|rg&0xFC);
  OutU16(0xCFC+rg&2,val);
  POPFD
}

U0 PCIWriteU32(I64 bus,I64 dev,I64 fun,I64 rg,I64 val)
{//Write U32 in PCI configspace at bus,dev,fun,reg.
  PUSHFD
  CLI
  OutU32(0xCF8,0x80000000|bus<<16|dev<<11|fun<<8|rg&0xFC);
  OutU32(0xCFC,val);
  POPFD
}

I64 PCIClassFind(I64 class_code,I64 n)
{/*Find bus,dev,fun of Nth class_code dev.

class_code is low three bytes
n is index starting at zero
Return: -1 not found
else bus,dev,fun.
*/
  I64 b,d,f,funs;
  for (b=0;b<256;b++)
    for (d=0;d<32;d++)
      if (PCIReadU16(b,d,0,0)!=0xFFFF) {
	if (PCIReadU8(b,d,0,0x0E)&0x80)
	  funs=8;
	else
	  funs=1;
	for (f=0;f<funs;f++)
	  if (PCIReadU16(b,d,f,0)!=0xFFFF &&
		PCIReadU32(b,d,f,8)>>8==class_code&0xFFFFFF) {
	    if (!n--)
	      return b<<16+d<<8+f;
	  }
      }
  return -1;
}
'''
(out/'PCIBIOS.HC').write_text(t,encoding='latin1')
fix('Kernel/KStart16.HC',[
 ('\tMOV\tAX,(BOOT_RAM_LIMIT-BOOT_STK_SIZE)/16\n','\tMOV\tAX,0x0300 //Stack in low memory, clear of the BIOS EBDA\n')])
if DIAG:
    t=(out/'DskAddDev.HC').read_text(encoding='latin1')
    old='  if (sys_boot_blk!=3 && !BootOnNVMe)\n    NVKMountAll;\n'
    assert t.count(old)==1
    t=t.replace(old,'  if (sys_boot_blk!=3 && !BootOnNVMe) {\n    DiagBeeps(7);\n    if (NVKMountAll)\n      DiagBeeps(8);\n    else\n      DiagBeeps(1,220,1500);\n  }\n',1)
    (out/'DskAddDev.HC').write_text(t,encoding='latin1')
    k=(base.parent/'KMain.HC').read_text(encoding='latin1')
    for old,new in [('  SysGlblsInit;\n','  DiagBeeps(1);\n  SysGlblsInit;\n'),
                    ('  UncachedAliasAlloc;\n','  UncachedAliasAlloc;\n  DiagBeeps(2);\n'),
                    ('  LoadKernel;\n  SysGrInit;\n','  LoadKernel;\n  DiagBeeps(1,1760);\n  SysGrInit;\n  DiagBeeps(3);\n'),
                    ('    MemSet(text.vga_text_alias,0,','    DiagBeeps(2,1760);\n    MemSet(text.vga_text_alias,0,'),
                    ('    MemSet(text.vga_alias,0,','    DiagBeeps(2,1760);\n    MemSet(text.vga_alias,0,'),
                    ('    text.raw_scrn_image=CAlloc(','    DiagBeeps(3,1760);\n    text.raw_scrn_image=CAlloc('),
                    ('  IntInit1;\n','  IntInit1;\n  DiagBeeps(4);\n'),
                    ('  IntsInit;\n','  IntsInit;\n  DiagBeeps(5);\n'),
                    ('  BlkDevsInitAll;\n','  DiagBeeps(6);\n  BlkDevsInitAll;\n'),
                    ('  LBts(&sys_run_level,RLf_BLKDEV);\n','  LBts(&sys_run_level,RLf_BLKDEV);\n  DiagBeeps(9);\n'),
                    ('  KbdMsInit;\n','  DiagBeeps(10);\n  KbdMsInit;\n')]:
        assert k.count(old)==1,old; k=k.replace(old,new)
    (out/'KMain.HC').write_text(k,encoding='latin1')
    k=(out/'KStart16.HC').read_text(encoding='latin1')
    old='@@40:\n\tCLI\n'
    assert k.count(old)==1
    tone=('@@40:\n//DIAG: one long tone means the kernel 16-bit start ran.\n'
      '\tMOV\tAL,0xB6\n\tOUT\t0x43,AL\n\tMOV\tAL,0x4C\n\tOUT\t0x42,AL\n\tMOV\tAL,0x05\n\tOUT\t0x42,AL\n'
      '\tIN\tAL,0x61\n\tOR\tAL,3\n\tOUT\t0x61,AL\n\tMOV\tECX,700000\n'
      '@@91:\tIN\tAL,0x80\n\tDEC\tECX\n\tJNZ\t@@91\n'
      '\tIN\tAL,0x61\n\tAND\tAL,0xFC\n\tOUT\t0x61,AL\n\tMOV\tECX,700000\n'
      '@@92:\tIN\tAL,0x80\n\tDEC\tECX\n\tJNZ\t@@92\n\tCLI\n')
    k=k.replace(old,tone)
    (out/'KStart16.HC').write_text(k,encoding='latin1')
# Build stamp: tools/build-image.sh checks that the image's kernels carry it, because a kernel
# that fails to compile in the build VM leaves the old Kernel.BIN.C in place without any error.
(out/'DskNVMe.HC').write_bytes((Path(__file__).parent/'DskNVMe.HC').read_bytes()+
    ('\npublic U8 kernel_rev[32]="KREV-%s";\npublic U8 calicos_ver[16]="%s";\n' %
     (os.environ.get('REV','dev'),CALICOS_VER)).encode('latin1'))
(out/'SysLog.HC').write_bytes((Path(__file__).parent/'SysLog.HC').read_bytes())
(out/'DskUsb.HC').write_bytes((Path(__file__).parent/'DskUsb.HC').read_bytes())
(out/'DskUsbL.HC').write_bytes((Path(__file__).parent/'DskUsbL.HC').read_bytes())
(out/'DskAhci.HC').write_bytes((Path(__file__).parent/'DskAhci.HC').read_bytes())
# Upstream bug: on machines with more than 4 GB, BlkPoolsInit gives the code heap
# 16 MB..2 GB as one block without checking E820. Real PCs (HP EliteDesk 705 G4) have
# ACPI/reserved holes and end low RAM at 1.5 GB, so the kernel writes into non-RAM and
# dies in LoadKernel. Build the code heap from E820 usable ranges instead.
bp=(base.parent/'Mem'/'BlkPool.HC').read_text(encoding='latin1')
old_bp="""  i=code_heap_limit-SYS_16MEG_AREA_LIMIT; //See $LK,"RLf_16MEG_SYS_CODE_BP",A="FF:::/Kernel/Mem/PageTables.HC,RLf_16MEG_SYS_CODE_BP"$
  BlkPoolAdd(sys_code_bp,SYS_16MEG_AREA_LIMIT,i>>MEM_PAG_BITS);
  mem_heap_limit=i+SYS_16MEG_AREA_LIMIT-1;
"""
cap_old="""  total=BIOSTotalMem;
"""
cap_new="""  total=BIOSTotalMem;
  //Use only the one usable E820 range that holds 16 MB, capped:
  //128 MB in safe mode, 512 MB otherwise. Real PCs have holes above it.
  for (i=0;m20[i].type;i++)
    if (m20[i].type==1 && m20[i].base<=SYS_16MEG_AREA_LIMIT &&
	  m20[i].base+m20[i].len>SYS_16MEG_AREA_LIMIT &&
	  m20[i].base+m20[i].len<total)
      total=m20[i].base+m20[i].len;
  if (sys_boot_blk==3) {
    if (total>0x8000000) total=0x8000000;
  } else if (total>0x20000000)
    total=0x20000000;
"""
assert bp.count(cap_old)==1
bp=bp.replace(cap_old,cap_new)
new_bp="""  mem_heap_limit=code_heap_limit-1;
  if (!m20->type)
    BlkPoolAdd(sys_code_bp,SYS_16MEG_AREA_LIMIT,
	  (code_heap_limit-SYS_16MEG_AREA_LIMIT)>>MEM_PAG_BITS);
  else
    for (i=0;m20[i].type;i++)
      if (m20[i].type==1) {//E820 usable only
	lo=m20[i].base;
	hi=m20[i].base+m20[i].len;
	if (lo<SYS_16MEG_AREA_LIMIT) lo=SYS_16MEG_AREA_LIMIT;
	if (hi>code_heap_limit) hi=code_heap_limit;
	lo=(lo+MEM_PAG_SIZE-1)&~(MEM_PAG_SIZE-1);
	hi&=~(MEM_PAG_SIZE-1);
	if (lo<hi)
	  BlkPoolAdd(sys_code_bp,lo,(hi-lo)>>MEM_PAG_BITS);
      }
"""
assert bp.count(old_bp)==1
(out/'BlkPool.HC').write_text(bp.replace(old_bp,new_bp),encoding='latin1')
files=['DskBlkDev','DskDrv','DskBlk','DskFmt','MakeBlkDev','DskAddDev','SysLog','DskNVMe','DskUsb','DskUsbL','DskAhci']
# Multicore: KInts.HC's asm loads the address of dev with "MOV EAX,&dev", and the kernel
# compiler emits no relocation for that 32-bit immediate (checked in Kernel.BIN.C's patch
# table, 26 Dec 2026), so it holds &dev minus the boot base. Core 0 never runs that path,
# but each application core does on its first timer tick (and on a wake IPI): it read a
# junk LAPIC address and took a General Protection fault, which is why multicore had
# been turned off here. The kernel now corrects both immediates itself before the
# interrupt vectors are set; verified on the HP: 8 cores run jobs, no faults.
kip=base.parent/'KInts.HC'
ki=kip.read_text(encoding='latin1')
old='U0 IntInit2()\n{'
assert ki.count(old)==1
ki=ki.replace(old,'''U0 IntDevFix(U8 *p)
{//"MOV EAX,&dev" then "MOV EDX,LAPIC_EOI": put the real &dev in. See kernel_overlay.py.
  I64 i;
  for (i=0;i<0x80;i++)
    if (p[i]==0xB8 && p[i+5]==0xBA && *(p+i+6)(U32 *)==LAPIC_EOI) {
      *(p+i+1)(U32 *)=&dev;
      return;
    }
}

U0 IntInit2()
{
  IntDevFix(INT_WAKE);
  IntDevFix(IRQ_TIMER);''')
(out/'KInts.HC').write_text(ki,encoding='latin1')
km=out/'KMain.HC'
k=(km if km.exists() else base.parent/'KMain.HC').read_text(encoding='latin1')
# CalicOS: the name on the first line the kernel prints (Terry's TempleOS and its version kept).
assert k.count('"TempleOS V%5.3f\\t%D %T\\n\\n"')==1
k=k.replace('"TempleOS V%5.3f\\t%D %T\\n\\n"','"CalicOS V%s, based on TempleOS V%%5.3f\\t%%D %%T\\n\\n"' % CALICOS_VER)
# Reboot: upstream resets through port 0x92 only, which the HP's AMD chipset ignores, so
# Reboot hung there. Port 0xCF9 is the chipset's reset control (2: prepare, 6: hard reset);
# tested on the HP 26 Dec 2026: it restarts and boots back unattended.
old='  OutU8(0x92,InU8(0x92)|1);\n  SysHlt;\n'
assert k.count(old)==1
# The 2009 MacBook Pro hung when 0x92 went first (it resets only the processor, and Apple's
# firmware then stops), so 0xCF9 goes first, as Linux does it (reboot=pci, its MacBookPro5
# quirk): keep the other bits, 2, wait 50 us, 6. Tested on the Mac 27 Dec 2026. 0x92 is the
# fallback for machines without 0xCF9.
k=k.replace(old,'  OutU8(0xCF9,(InU8(0xCF9)&~6)|2);\n  Busy(50);\n  OutU8(0xCF9,(InU8(0xCF9)&~6)|6);\n'
            '  Busy(100000);\n  OutU8(0x92,InU8(0x92)|1);\n  SysHlt;\n',1)
# HPET with a 32-bit counter (capability bit 13 clear): the HP's AMD one. At 14.3 MHz it wraps
# every 300 s, so tS jumped back to 0 every 5 minutes. The window manager then slept until tS
# was back where it had been, which never came: the screen froze and the USB keyboard and
# mouse (read from its loop) went dead about 5 minutes after start-up. Such an HPET is not
# used; tS then counts with the PIT and the jiffies, as on machines without an HPET.
old='  if (100000<i.u32[1]<1000000000) {\n    cnts.HPET_freq'
assert k.count(old)==1
k=k.replace(old,'  if (100000<i.u32[1]<1000000000 && i&0x2000) {//CalicOS: 64-bit counters only\n    cnts.HPET_freq',1)
km.write_text(k,encoding='latin1')
# Video step 3 (docs/VIDEO.md): draw at the screen's own size. The kernel has gr_width and
# gr_height, set at start-up from the UEFI framebuffer (GrSizeInit, in Display.HC below), and
# its own files use them in place of GR_WIDTH/GR_HEIGHT. KernelA.HH keeps the 640x480 defines:
# Adam replaces them with the kernel's values when it finds them (GrGlbls.HC), as TempleOS
# already does for TEXT_COLS, and keeps 640x480 on a kernel without them. The build machine
# boots its old kernel with the new Adam files once, so both must work.
fix('Kernel/KGlbls.HC',[('CTextGlbls\ttext;','CTextGlbls\ttext;\nI64 gr_width=640,gr_height=480; //The drawing size. See GrSizeInit')])
fix('Adam/Gr/GrGlbls.HC',[('//Allows consts to be used instead of vars.\n',
  '//Allows consts to be used instead of vars.\n'
  '//CalicOS: the drawing size is the kernel\'s gr_width x gr_height (the screen\'s own).\n'
  'CHashExport *gr_size_sym=HashFind("gr_width",adam_task->hash_table,HTT_EXPORT_SYS_SYM);;\n'
  'if (gr_size_sym) DefinePrint("GR_WIDTH","%d",*gr_size_sym->val(I64 *));;\n'
  'gr_size_sym=HashFind("gr_height",adam_task->hash_table,HTT_EXPORT_SYS_SYM);;\n'
  'if (gr_size_sym) DefinePrint("GR_HEIGHT","%d",*gr_size_sym->val(I64 *));;\n')])
d=(out/'Display.HC').read_text(encoding='latin1')
old='U8 *raw_efi_fb=NULL;\n'
assert d.count(old)==1
d=d.replace(old,'''U0 GrSizeInit()
{//The drawing size: the one asked for in VIDEO.TXT (f[8],f[9], from the loader), else the UEFI
//screen's own; never larger than the screen, in whole 8x8 text cells, at most 1920x1200. The
//display driver enlarges a smaller picture to fill the screen (GrDisp.HC).
//640x480 for old BIOS (VGA) start, or when the loader sets mode bit 0 (VIDEO.TXT "scaled").
  U32 *f=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	46*sizeof(CMemE820);
  I64 w,h;
  gr_width=640;
  gr_height=480;
  if (f[0]!='TEFI' || f[1]&1) return;
  w=f[4];
  h=f[5];
  if (f[8]>=640 && f[9]>=480 && f[8]<=w && f[9]<=h) {
    w=f[8];
    h=f[9];
  }
  w&=~7;
  h&=~7;
  if (w>1920) w=1920;
  if (h>1200) h=1200;
  if (w<640 || h<480) return;
  gr_width=w;
  gr_height=h;
}

'''+old,1)
(out/'Display.HC').write_text(d,encoding='latin1')
k=km.read_text(encoding='latin1')
for old,new_ in [('  } else { //if 640x480 16 color\n','  } else { //if 640x480 16 color (or the UEFI screen\'s size)\n    GrSizeInit;\n'),
  ('    MemSet(text.vga_alias,0,GR_WIDTH*GR_HEIGHT>>3);\n',
   '    if (GR_WIDTH==640 && GR_HEIGHT==480)\n      MemSet(text.vga_alias,0,GR_WIDTH*GR_HEIGHT>>3);\n'
   '    else //Larger than VGA memory (UEFI only): the raw text planes go to RAM instead\n'
   '      text.vga_alias=CAlloc(GR_WIDTH*GR_HEIGHT>>3);\n')]:
    assert k.count(old)==1,old
    k=k.replace(old,new_)
km.write_text(k,encoding='latin1')
for n in ['Display.HC','KMain.HC','Mouse.HC']:
    t=(out/n).read_text(encoding='latin1')
    assert 'GR_WIDTH' in t,n
    (out/n).write_text(t.replace('GR_WIDTH','gr_width').replace('GR_HEIGHT','gr_height'),encoding='latin1')
stage=''.join(f'Copy("T:/{n}.HC","%C:/Kernel/BlkDev/{n}.HC.Z");\n' for n in files)
stage+='Copy("T:/BlkPool.HC","%C:/Kernel/Mem/BlkPool.HC.Z");\n'
stage+='Copy("T:/PageTables.HC","%C:/Kernel/Mem/PageTables.HC.Z");\n'
stage+='Copy("T:/MemPhysical.HC","%C:/Kernel/Mem/MemPhysical.HC.Z");\n'
stage+='Copy("T:/KStart16.HC","%C:/Kernel/KStart16.HC.Z");\n'
stage+='Copy("T:/Mouse.HC","%C:/Kernel/SerialDev/Mouse.HC.Z");\n'
stage+='Copy("T:/Message.HC","%C:/Kernel/SerialDev/Message.HC.Z");\n'
stage+='Copy("T:/GrPalette.HC","%C:/Adam/Gr/GrPalette.HC.Z");\n'
stage+='Copy("T:/GrDisp.HC","%C:/Adam/Gr/GrDisp.HC.Z");\n'
stage+='Copy("T:/MakeGr.HC","%C:/Adam/Gr/MakeGr.HC.Z");\n'
stage+='Copy("T:/GrScrn.HC","%C:/Adam/Gr/GrScrn.HC.Z");\n'
stage+='Copy("T:/GrInitB.HC","%C:/Adam/Gr/GrInitB.HC.Z");\n'
stage+='Copy("T:/WinMgr.HC","%C:/Adam/WinMgr.HC.Z");\n'
stage+='Copy("T:/DocBin.HC","%C:/Adam/DolDoc/DocBin.HC.Z");\n'
stage+='Copy("T:/CtrlsA.HC","%C:/Adam/Ctrls/CtrlsA.HC.Z");\n'
stage+='Copy("T:/Display.HC","%C:/Kernel/Display.HC.Z");\n'
stage+='Copy("T:/PCIBIOS.HC","%C:/Kernel/PCIBIOS.HC.Z");\n'
stage+=''.join(f'Copy("T:/{n}.HC","%C:/Adam/Opt/Boot/{n}.HC.Z");\n' for n in ['BootMHD','BootMHD2','BootHD','BootMHDIns'])
stage+='Copy("T:/KMain.HC","%C:/Kernel/KMain.HC.Z");\n'
stage+='Copy("T:/KGlbls.HC","%C:/Kernel/KGlbls.HC.Z");\n'
stage+='Copy("T:/GrGlbls.HC","%C:/Adam/Gr/GrGlbls.HC.Z");\n'
stage+='Copy("T:/KInts.HC","%C:/Kernel/KInts.HC.Z");\n'
for d in 'CD':
    (out/f'Stage{d}.HC').write_text(stage.replace('%C',d))
