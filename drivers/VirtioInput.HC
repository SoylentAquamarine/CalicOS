#help_index "Devices"
//VirtioInput.HC - virtio keyboards, mice and tablets, 1AF4:1052: QEMU's virtio-keyboard,
//virtio-mouse and virtio-tablet. Virtio 1.0 over PCI memory (VirtioPci.HC).
//
//HOW IT WORKS: the device sends Linux-style input events, 8 bytes each (type, code, value),
//into buffers we put in queue 0. A task looks at the used ring every 10 ms, turns each event
//into what the kernel's USB code would send (scan codes for keys, PS/2 packets for a mouse,
//a position for a tablet) and gives the buffer back. Linux key codes 1-88 are the PC's scan
//codes; the few others are looked up below.
//
//SAFETY: the device writes only into the event buffers set up here, 8 bytes each; each event
//is copied out before it is looked at.

#define VI_MAX		4	//Devices
#define VI_QN		64	//Event buffers for each

#define VI_KBD		0
#define VI_MOUSE	1
#define VI_TABLET	2

class CViDesc
{
  I64	addr;
  U32	len;
  U16	flags,next;
};

class CViDev
{
  CVio	v;
  I64	kind,last_used,bttns,dx,dy,dz,x,y,x_max,y_max;
  CViDesc *desc;
  U16	*avail,*used;
  U8	*ev;
};

CViDev *vi_dev=NULL;
I64 vi_cnt=0,vi_events=0;	//vi_events: how many came in, for tests
CTask *vi_task=NULL;
//The kernel's USB code turns these into keys and mouse packets. They aren't declared for
//drivers (not public), so they are found by name in VirtioInputFind.
U0 (*vi_key)(I64 code,Bool up)=NULL;
U0 (*vi_ms_pkt)(I64 bttns,I64 dx,I64 dy,I64 dz)=NULL;

I64 VInpKey(I64 k)
{//Linux key code to PC scan code (set 1); 0x100 means an 0xE0 prefix. 0 if unknown.
  if (1<=k<=88) return k;
  switch (k) {
    case 96:  return 0x11C;		//Keypad Enter
    case 97:  return 0x11D;		//Right Ctrl
    case 98:  return 0x135;		//Keypad /
    case 99:  return 0x137;		//Print Screen
    case 100: return 0x138;		//Right Alt
    case 102: return 0x147;		//Home
    case 103: return 0x148;		//Up
    case 104: return 0x149;		//Page Up
    case 105: return 0x14B;		//Left
    case 106: return 0x14D;		//Right
    case 107: return 0x14F;		//End
    case 108: return 0x150;		//Down
    case 109: return 0x151;		//Page Down
    case 110: return 0x152;		//Insert
    case 111: return 0x153;		//Delete
    case 125: return 0x15B;		//Left Windows key
    case 126: return 0x15C;		//Right Windows key
    case 127: return 0x15D;		//Menu key
  }
  return 0;
}

U0 VInpEvent(CViDev *d,I64 type,I64 code,I64 val)
{
  I64 b;
  vi_events++;
  switch (type) {
    case 1:				//EV_KEY: a key or a button
      if (code>=0x110 && code<=0x112) {	//Left, right, middle button
	b=1<<(code-0x110);		//Bits 0, 1, 2 as in PS/2 packets
	if (val)
	  d->bttns|=b;
	else
	  d->bttns&=~b;
      } else if (d->kind==VI_KBD)
	(*vi_key)(VInpKey(code),!val);
      break;
    case 2:				//EV_REL: mouse movement
      if (code==0) d->dx+=val;
      if (code==1) d->dy+=val;
      if (code==8) d->dz+=val;
      break;
    case 3:				//EV_ABS: tablet position
      if (code==0) d->x=val;
      if (code==1) d->y=val;
      break;
    case 0:				//EV_SYN: the end of one report
      if (d->kind==VI_MOUSE) {
	(*vi_ms_pkt)(d->bttns,ClampI64(d->dx,-255,255),ClampI64(-d->dy,-255,255),
	      ClampI64(-d->dz,-8,7));
	d->dx=d->dy=d->dz=0;
      } else if (d->kind==VI_TABLET && d->x_max>0 && d->y_max>0)
	MsSet(ClampI64(d->x,0,d->x_max)*GR_WIDTH/(d->x_max+1),
	      ClampI64(d->y,0,d->y_max)*GR_HEIGHT/(d->y_max+1),ms.pos.z,
	      d->bttns&1,(d->bttns>>1)&1);
      break;
  }
}

U0 VInpPoll(I64)
{//Collect events from every device, every 10 ms.
  I64 i,id,val;
  U16 e[4];
  Bool back;
  CViDev *d;
  while (TRUE) {
    for (i=0;i<vi_cnt;i++) {
      d=&vi_dev[i];
      back=FALSE;
      while (d->used[1]!=d->last_used) {
	id=*(d->used(U8 *)+4+8*(d->last_used%VI_QN))(U32 *);
	d->last_used=(d->last_used+1)&0xFFFF;
	if (id<VI_QN) {
	  MemCpy(e,d->ev+id*8,8);
	  val=e[2]|e[3]<<16;
	  if (val&0x80000000)
	    val-=0x100000000;		//A signed 32-bit number
	  VInpEvent(d,e[0],e[1],val);
	  d->avail[2+(d->avail[1]%VI_QN)]=id;	//Give the buffer back
	  d->avail[1]=d->avail[1]+1;
	  back=TRUE;
	}
      }
      if (back)
	VioNotify(&d->v,0);
    }
    Sleep(10);
  }
}

I64 VInpCfg(CViDev *d,I64 sel,I64 sub)
{//Ask the device a question: returns the size of the answer, which is at devcfg+8.
  *(d->v.devcfg)(U8 *)=sel;
  *(d->v.devcfg+1)(U8 *)=sub;
  return *(d->v.devcfg+2)(U8 *);
}

U0 VirtioInputInit(CHwDev *hw)
{
  CViDev *d;
  U8 *mem;
  I64 i;
  if (vi_cnt>=VI_MAX)
    return;
  d=&vi_dev[vi_cnt];
  MemSet(d,0,sizeof(CViDev));
  if (!VioCaps(hw,&d->v) || !VioStart(hw,&d->v))
    return;
  d->kind=VI_KBD;
  if (VInpCfg(d,0x11,3)) {		//It reports absolute positions: a tablet
    d->kind=VI_TABLET;
    if (VInpCfg(d,0x12,0)) d->x_max=*(d->v.devcfg+12)(U32 *);	//ABS_X: min, max...
    if (VInpCfg(d,0x12,1)) d->y_max=*(d->v.devcfg+12)(U32 *);
  } else if (VInpCfg(d,0x11,2))		//It reports movement: a mouse
    d->kind=VI_MOUSE;
  mem=CAllocAligned(4096,4096,adam_task->code_heap);	//Below 2 GB: the device can reach it
  d->desc=mem;
  d->avail=mem+1024;
  d->used=mem+2048;
  d->ev=CAllocAligned(VI_QN*8,16,adam_task->code_heap);
  for (i=0;i<VI_QN;i++) {
    d->desc[i].addr=d->ev+i*8;
    d->desc[i].len=8;
    d->desc[i].flags=2;			//The device writes it
    d->avail[2+i]=i;
  }
  d->avail[1]=VI_QN;
  if (!VioQueue(&d->v,0,VI_QN,d->desc,d->avail,d->used))
    return;
  VioStatus(&d->v,15);			//DRIVER_OK
  VioNotify(&d->v,0);
  switch (d->kind) {
    case VI_KBD:    StrCpy(hw->note,"keyboard"); break;
    case VI_MOUSE:  StrCpy(hw->note,"mouse"); break;
    case VI_TABLET: StrPrint(hw->note,"tablet %dx%d",d->x_max+1,d->y_max+1); break;
  }
  if (d->kind!=VI_KBD) {
    ms_hard.installed=TRUE;
    ms_hard.pkt_size=4;
    ms_hard.has_wheel=TRUE;
  }
  vi_cnt++;
}

U0 VirtioInputFind()
{//Every virtio input device. Called from MakeDrivers after HwScan.
  CHwDev *hw=hw_dev_head.next;
  CHashExport *e1=HashFind("UsbKey",adam_task->hash_table,HTT_EXPORT_SYS_SYM),
	*e2=HashFind("UsbMsPkt",adam_task->hash_table,HTT_EXPORT_SYS_SYM);
  if (!e1 || !e2)
    return;				//A kernel without them: older than 28 Dec 2026
  vi_key=e1->val;
  vi_ms_pkt=e2->val;
  if (!vi_dev)
    vi_dev=CAlloc(VI_MAX*sizeof(CViDev),adam_task);
  if (vi_task) {
    Kill(vi_task);
    vi_task=NULL;
  }
  vi_cnt=0;
  while (hw!=&hw_dev_head) {
    if (VioModern(hw,0x1052,0x1052))
      VirtioInputInit(hw);
    hw=hw->next;
  }
  if (vi_cnt)
    vi_task=Spawn(&VInpPoll,NULL,"virtio input",,adam_task);
}
