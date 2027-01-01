//DrawTime.HC - how long does it take to put a picture on the screen? (docs/VIDEO.md)
//  ExeFile("C:/Home/DrawTime.HC");		It starts by itself. Again: DrawTime;
//
//It shows the picture that is there once more: 20 times with nothing changed, 20 times with every dot
//written again. Then the same picture is copied to the screen in four ways, to see what wider writes bring:
//4, 8 and 16 bytes at a time, and 8 with the processor's own copy instruction. Then the screen sizes the firmware offered at this start, from TOSLOAD.TXT.
//It writes no file, changes no setting and no processor register, and the picture stays the same.
//While one picture is written nothing else runs on this processor: the longest time is printed.
//It gives the others their turn after each picture, and stops early when pictures are slow: after
//DT_LONG seconds of drawing at most one more picture comes.

#include "::/System/Boot/BootPath"

#define DT_TIMES	20
#define DT_LONG		2.0	//Seconds of drawing for one row of the table
#define DT_COPIES	6	//Of each way
#define DT_COPY_LONG	0.5

asm {
//Each: U8 *dst,U8 *src,I64 n. N in bytes, a multiple of 16. The screen is only written, never read.
//SFENCE at the end: everything has left the processor when the time is taken.
DT_COPY4::
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	MOV	RDI,U64 SF_ARG1[RBP]
	MOV	RSI,U64 SF_ARG2[RBP]
	MOV	RCX,U64 SF_ARG3[RBP]
@@05:	MOV	EAX,U32 [RSI]
	MOV	U32 [RDI],EAX
	ADD	RSI,4
	ADD	RDI,4
	SUB	RCX,4
	JA	@@05
	DU8	0x0F,0xAE,0xF8;	//SFENCE
	POP	RDI
	POP	RSI
	POP	RBP
	RET1	24
DT_COPY8::
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	MOV	RDI,U64 SF_ARG1[RBP]
	MOV	RSI,U64 SF_ARG2[RBP]
	MOV	RCX,U64 SF_ARG3[RBP]
@@05:	MOV	RAX,U64 [RSI]
	MOV	U64 [RDI],RAX
	ADD	RSI,8
	ADD	RDI,8
	SUB	RCX,8
	JA	@@05
	DU8	0x0F,0xAE,0xF8;	//SFENCE
	POP	RDI
	POP	RSI
	POP	RBP
	RET1	24
DT_COPY_REP::
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	CLD
	MOV	RDI,U64 SF_ARG1[RBP]
	MOV	RSI,U64 SF_ARG2[RBP]
	MOV	RCX,U64 SF_ARG3[RBP]
	SHR	RCX,3
	REP_MOVSQ
	DU8	0x0F,0xAE,0xF8;	//SFENCE
	POP	RDI
	POP	RSI
	POP	RBP
	RET1	24
DT_COPY16::	//XMM0 is saved and restored with every task and by the timer
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	MOV	RDI,U64 SF_ARG1[RBP]
	MOV	RSI,U64 SF_ARG2[RBP]
	MOV	RCX,U64 SF_ARG3[RBP]
@@05:	DU8	0xF3,0x0F,0x6F,0x06;	//MOVDQU XMM0,[RSI]
	DU8	0x66,0x0F,0x7F,0x07;	//MOVDQA [RDI],XMM0: RDI must be a multiple of 16
	ADD	RSI,16
	ADD	RDI,16
	SUB	RCX,16
	JA	@@05
	DU8	0x0F,0xAE,0xF8;	//SFENCE
	POP	RDI
	POP	RSI
	POP	RBP
	RET1	24
}
_extern DT_COPY4 U0 DtCopy4(U8 *dst,U8 *src,I64 n);
_extern DT_COPY8 U0 DtCopy8(U8 *dst,U8 *src,I64 n);
_extern DT_COPY_REP U0 DtCopyRep(U8 *dst,U8 *src,I64 n);
_extern DT_COPY16 U0 DtCopy16(U8 *dst,U8 *src,I64 n);

Bool dt_page=TRUE;	//Say how the screen's memory is mapped. ScrnWc.HC maps it itself
F64 dt_most=0;	//The longest time nothing else could run

U0 DtWait()
{//Until the window manager isn't in the middle of a picture
  do Sleep(10);
  while (Bt(&sys_semas[SEMA_REFRESH_IN_PROGRESS],0));
}

F64 DtOne(Bool all)
{//Seconds for one picture. No turn for anyone between the two updates
  F64 t0,t1,t2;
  DtWait;
  t0=tS;
  if (!all) (*disp_drv->update)();	//So that nothing has changed for the one that counts
  t1=tS;
  if (all) VGAFlush;
  (*disp_drv->update)();
  t2=tS;
  if (t2-t0>dt_most) dt_most=t2-t0;
  return t2-t1;
}

U0 DtRow(U8 *name,Bool all)
{
  I64 n=0;
  F64 t,sum=0,least=1000,most=0;
  while (n<DT_TIMES && sum<DT_LONG) {
    t=DtOne(all);
    sum+=t;
    if (t<least) least=t;
    if (t>most) most=t;
    n++;
  }
  "%-20s %3d times: %9.3f ms least, %9.3f middle, %9.3f most\n",name,n,least*1000,sum/n*1000,most*1000;
}

U0 DtPicture(U32 *b)
{//The picture on the screen, as the driver would write it, in ordinary memory
  I64 x,y,i,c,v;
  U32 *row;
  MemSetU32(b,0,efi_fb->pitch*efi_fb->height);
  for (y=0;y<GR_HEIGHT;y++) {
    row=b+efi_ry[y]*efi_fb->pitch;
    for (x=0;x<GR_WIDTH;x++) {
      c=gr.dc2->body[y*gr.dc2->width_internal+x];
      if (c==0x80) {
	v=gr32[y*GR_WIDTH+x];
	if (!efi_fb->format) v=(v>>16&0xFF)|(v&0xFF00)|(v&0xFF)<<16;
      } else
	v=efi_pal[c&15];
      for (i=efi_cx[x];i<efi_cx[x+1];i++) row[i]=v;
    }
    for (i=efi_ry[y]+1;i<efi_ry[y+1];i++) MemCpy(b+i*efi_fb->pitch,row,efi_fb->pitch*4);
  }
}

U0 DtWay(U8 *name,I64 way,U8 *b)
{
  I64 n=0,size=(efi_fb->pitch*efi_fb->height*4)&~15;
  F64 t0,t1,t2,sum=0,least=1000;
  while (n<DT_COPIES && sum<DT_COPY_LONG) {
    DtWait;
    t0=tS;
    DtPicture(b);	//No turn for anyone until it is on the screen: it is the picture of this moment
    t1=tS;
    switch (way) {
      case 0: DtCopy4(efi_fb_base,b,size);	break;
      case 1: DtCopy8(efi_fb_base,b,size);	break;
      case 2: DtCopyRep(efi_fb_base,b,size);	break;
      case 3: DtCopy16(efi_fb_base,b,size);	break;
    }
    t2=tS;
    if (t2-t0>dt_most) dt_most=t2-t0;
    sum+=t2-t1;
    if (t2-t1<least) least=t2-t1;
    n++;
  }
  "%-20s %3d times: %9.3f ms least, %9.3f middle, %7.1f MB/s\n",name,n,least*1000,sum/n*1000,size/least/1000000;
}

U0 DtWays()
{
  U8 *b;
  I64 e=*MemPageTable(efi_fb_base);
  if (dt_page) "The screen's page: PWT %d, PCD %d, PAT %d (0 1 0: UC-, the firmware's range registers decide)\n",e>>3&1,e>>4&1,e>>12&1;
  if (efi_fb_base&15) {
    "The screen doesn't begin at a multiple of 16: no copies.\n";
    return;
  }
  b=MAlloc(efi_fb->pitch*efi_fb->height*4);
  DtWay("4 bytes at a time",0,b);
  DtWay("8 bytes",1,b);
  DtWay("8 bytes, REP MOVSQ",2,b);
  DtWay("16 bytes",3,b);
  Free(b);
}

U0 DtLine(U8 *log,U8 *start)
{//The line of the loader's log that begins with START
  U8 *p=StrMatch(start,log),*st;
  I64 n=0;
  if (!p) {
    "No line \"%s\" in TOSLOAD.TXT\n",start;
    return;
  }
  while (p[n] && p[n]!='\n' && p[n]!='\r') n++;
  st=CAlloc(n+1);
  MemCpy(st,p,n);
  "%s\n",st;
  Free(st);
}

U0 DtModes()
{
  U8 path[64],*log;
  BootFilePath(path,'C',"TOSLOAD.TXT");
  log=BootRead(path);
  if (log) {
    DtLine(log,"GOP modes");
    DtLine(log,"Using ");
    Free(log);
  } else
    "No %s\n",path;
}

public U0 DrawTime()
{
  F64 t0=tS;
  if (!disp_drv || disp_drv!=&disp_fb || gr_boot[0] || Gs->num) {
    "DrawTime: only on the desktop of a UEFI start, on the first processor.\n";
    return;
  }
  dt_most=0;
  "Drawn %d by %d, screen %d by %d, %d dots a line, layout %d, at %X\n",GR_WIDTH,GR_HEIGHT,
	efi_fb->width,efi_fb->height,efi_fb->pitch,efi_fb->format,efi_fb->fb;
  DtRow("Nothing changed",FALSE);
  DtRow("Everything changed",TRUE);
  DtWays;
  "Held up the others for %0.3f ms at most. A picture is due every %0.1f ms.\n",dt_most*1000,WINMGR_PERIOD*1000;
  DtModes;
  "DrawTime: done in %0.1f s\n",tS-t0;
}
DrawTime;
