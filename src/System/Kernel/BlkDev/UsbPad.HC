//USB game controllers: joysticks, gamepads, steering wheels, and the adapters that old
//controllers plug into (Atari joystick, paddles, keypad). EXPERIMENTAL: tried with a pretended
//controller in QEMU (tools/tests/usb_pad.py), not yet with a real one.
//
//One driver for all that follow the standard: USB HID 1.11 and the HID Usage Tables. The device
//itself describes where in its messages each axis and button is. Xbox controllers don't follow it.
//DskUsb.HC includes this file. Programs read pads[], see CPad in KernelA.HH.

CPad pads[PAD_MAX];

class CPadMap
{//Where things are in the message of pads[same number]. Places count in bits; 0 is "not there",
//so they are stored one higher.
  CUsbDev *dev;
  I64 id,bits;			//Message number, 0 if it has none; the bits it needs
  I64 a_off[PAD_AXES],a_size[PAD_AXES],a_min[PAD_AXES],a_max[PAD_AXES];
  I64 h_off,h_size,h_min,h_max,d_off[4],b_off[32];
};
CPadMap pad_map[PAD_MAX];

U0 PadGone(CUsbDev *d)
{//Unplugged
  I64 i;
  for (i=0;i<PAD_MAX;i++)
    if (pad_map[i].dev==d) {
      pads[i].on=FALSE;
      MemSet(&pad_map[i],0,sizeof(CPadMap));
      MemSet(&pads[i],0,sizeof(CPad));
    }
}

I64 PadNew(CUsbDev *d,I64 id)
{//A free place, -1 if there is none
  I64 i;
  for (i=0;i<PAD_MAX;i++)
    if (!pad_map[i].dev) {
      MemSet(&pads[i],0,sizeof(CPad));
      MemSet(&pad_map[i],0,sizeof(CPadMap));
      pads[i].hat=-1;
      pad_map[i].dev=d;
      pad_map[i].id=id;
      return i;
    }
  return -1;
}

U0 PadField(I64 p,I64 use,I64 off,I64 size,I64 lmin,I64 lmax)
{//use is page<<16|usage
  CPadMap *m=&pad_map[p];
  I64 a=-1,u=use&0xFFFF;
  if (size<1 || size>32) return;
  switch (use>>16) {
    case 1:
      if (0x30<=u<=0x37) a=u-0x30;
      else if (u==0x39 && !m->h_off && lmax>lmin) {
	m->h_off=off+1;
	m->h_size=size;
	m->h_min=lmin;
	m->h_max=lmax;
	pads[p].has_hat=TRUE;
      } else if (0x90<=u<=0x93) {//Direction buttons: up, down, right, left
	m->d_off[u-0x90]=off+1;
	pads[p].has_hat=TRUE;
      } else return;
      break;
    case 2:			//Steering wheels: wheel, accelerator, brake
      if (u==0xC8) a=0;
      else if (u==0xC4) a=2;
      else if (u==0xC5) a=5;
      else return;
      break;
    case 9:
      if (!(1<=u<=32) || m->b_off[u-1]) return;
      m->b_off[u-1]=off+1;
      if (u>pads[p].btn_n) pads[p].btn_n=u;
      break;
    default: return;
  }
  if (a>=0) {
    if (m->a_off[a] || lmax<=lmin) return;
    m->a_off[a]=off+1;
    m->a_size[a]=size;
    m->a_min[a]=lmin;
    m->a_max[a]=lmax;
    pads[p].axes|=1<<a;
  }
  if (off+size>m->bits) m->bits=off+size;
}

I64 PadParse(CUsbDev *d,U8 *r,I64 n)
{//Read the description. Returns how many controllers it holds: adapters for two have two.
  I64 i=0,k,tag,sz,v,sv,page=0,rsize=0,rcount=0,lmin=0,lmax=0,mx=0,id=0,off=0,depth=0,p=-1,res=0,
	nu=0,umin=0,umax=0,uu,sp=0,u[32],st[24];
  Bool game=FALSE;
  while (i<n) {
    tag=r[i];
    if (tag==0xFE) break;	//Long item: nobody uses them
    sz=tag&3;
    if (sz==3) sz=4;
    if (i+1+sz>n) break;
    v=0;
    for (k=0;k<sz;k++)
      v|=r[i+1+k]<<(8*k);
    sv=v;			//The same with its sign
    if (sz && v&(1<<(8*sz-1))) sv=v-(1<<(8*sz));
    switch (tag&0xFC) {
      case 0x04: page=v; break;
      case 0x14: lmin=sv; break;
      case 0x24: lmax=sv; mx=v; break;
      case 0x74: rsize=v; break;
      case 0x94: rcount=v; break;
      case 0x84:		//Message number: places count from the byte after it
	id=v;
	off=0;
	p=-1;
	break;
      case 0xA4:		//Push
	if (sp<4) {
	  st[sp*6]=page; st[sp*6+1]=lmin; st[sp*6+2]=lmax;
	  st[sp*6+3]=rsize; st[sp*6+4]=rcount; st[sp*6+5]=mx;
	  sp++;
	}
	break;
      case 0xB4:		//Pop
	if (sp) {
	  sp--;
	  page=st[sp*6]; lmin=st[sp*6+1]; lmax=st[sp*6+2];
	  rsize=st[sp*6+3]; rcount=st[sp*6+4]; mx=st[sp*6+5];
	}
	break;
      case 0x08: if (nu<32) u[nu++]=v; break;
      case 0x18: umin=v; break;
      case 0x28: umax=v; break;
      case 0xA0:		//Collection. The outermost says what the device is
	if (!depth) {
	  uu=0;
	  if (nu) uu=u[0];
	  if (!(uu>>16)) uu|=page<<16;
	  game= uu==0x10004 || uu==0x10005 || uu==0x10008;
	  p=-1;
	}
	depth++;
	nu=0; umin=0; umax=0;
	break;
      case 0xC0:
	if (depth) depth--;
	if (!depth) game=FALSE;
	nu=0; umin=0; umax=0;
	break;
      case 0x80:		//Input
	if (rcount>1024 || rsize>1024) return res;	//Nonsense
	if (game && !(v&1) && v&2 && !(v&4))	//Data, one place for each, absolute
	  for (k=0;k<rcount;k++) {
	    uu=0;
	    if (k<nu) uu=u[k];
	    else if (umax && umin+k-nu<=umax) uu=umin+k-nu;
	    else if (nu) uu=u[nu-1];
	    if (!(uu>>16)) uu|=page<<16;
	    if (p<0 && (uu>>16==9 || 0x10030<=uu<=0x10037 || uu==0x10039 ||
		  0x10090<=uu<=0x10093 || uu==0x200C8)) {
	      p=PadNew(d,id);
	      if (p>=0) res++;
	    }
	    if (p>=0) {
	      if (lmin>=0 && lmax<0)	//Written as 255 in one byte: not -1
		PadField(p,uu,off+k*rsize,rsize,lmin,mx);
	      else
		PadField(p,uu,off+k*rsize,rsize,lmin,lmax);
	    }
	  }
	off+=rsize*rcount;
	nu=0; umin=0; umax=0;
	break;
      case 0x90:		//Output
      case 0xB0:		//Feature
	nu=0; umin=0; umax=0;
	break;
    }
    i+=1+sz;
  }
  return res;
}

U0 PadIn(CUsbDev *d,U8 *msg,I64 len)
{//A message from controller d
  I64 i,j,n,v,b,dir;
  U8 *r;
  CPad *p;
  CPadMap *m;
  for (i=0;i<PAD_MAX;i++) {
    m=&pad_map[i];
    p=&pads[i];
    r=msg;
    n=len;
    if (m->dev==d && m->id) {
      if (n>0 && r[0]==m->id) {
	r++;
	n--;
      } else
	n=0;
    }
    if (m->dev==d && n>0 && n*8>=m->bits) {
      for (j=0;j<PAD_AXES;j++)
	if (m->a_off[j]) {
	  v=UsbTabBits(r,n,m->a_off[j]-1,m->a_size[j]);
	  if (m->a_min[j]<0 && v&(1<<(m->a_size[j]-1))) v-=1<<m->a_size[j];
	  v=ClampI64(v,m->a_min[j],m->a_max[j]);
	  p->ax[j]=((v-m->a_min[j])*65535)/(m->a_max[j]-m->a_min[j])-32768;
	}
      b=0;
      for (j=0;j<32;j++)
	if (m->b_off[j] && UsbTabBits(r,n,m->b_off[j]-1,1)) b|=1<<j;
      p->btns=b;
      dir=0;
      if (m->a_off[0]) {
	if (p->ax[0]<-16384) dir|=PADF_LEFT;
	if (p->ax[0]>16384) dir|=PADF_RIGHT;
      }
      if (m->a_off[1]) {
	if (p->ax[1]<-16384) dir|=PADF_UP;
	if (p->ax[1]>16384) dir|=PADF_DOWN;
      }
      p->hat=-1;
      if (m->h_off) {
	v=UsbTabBits(r,n,m->h_off-1,m->h_size);
	if (m->h_min<0 && v&(1<<(m->h_size-1))) v-=1<<m->h_size;
	if (m->h_min<=v<=m->h_max)	//Outside: let go
	  p->hat=((v-m->h_min)*8)/(m->h_max-m->h_min+1);
      }
      switch (p->hat) {
	case 0: dir|=PADF_UP; break;
	case 1: dir|=PADF_UP|PADF_RIGHT; break;
	case 2: dir|=PADF_RIGHT; break;
	case 3: dir|=PADF_DOWN|PADF_RIGHT; break;
	case 4: dir|=PADF_DOWN; break;
	case 5: dir|=PADF_DOWN|PADF_LEFT; break;
	case 6: dir|=PADF_LEFT; break;
	case 7: dir|=PADF_UP|PADF_LEFT; break;
      }
      if (m->d_off[0] && UsbTabBits(r,n,m->d_off[0]-1,1)) dir|=PADF_UP;
      if (m->d_off[1] && UsbTabBits(r,n,m->d_off[1]-1,1)) dir|=PADF_DOWN;
      if (m->d_off[2] && UsbTabBits(r,n,m->d_off[2]-1,1)) dir|=PADF_RIGHT;
      if (m->d_off[3] && UsbTabBits(r,n,m->d_off[3]-1,1)) dir|=PADF_LEFT;
      p->dir=dir;
      p->msgs++;
    }
  }
}

Bool PadSetup(CUsbDev *d,U8 *desc,I64 n,
	Bool (*ctl)(CUsbDev *d,I64 rt,I64 req,I64 val,I64 idx,I64 len,U8 *buf))
{//TRUE if the HID device with this description is a game controller. Then it is ready for use.
  I64 i,j,cnt=PadParse(d,desc,n),id=0,len;
  U8 b[64],name[32];
  if (!cnt) return FALSE;
  name[0]=0;
  if ((*ctl)(d,0x80,6,0x100,0,18,b)) {
    id=(b[8]|b[9]<<8)<<16|b[10]|b[11]<<8;
    if (b[15] && (*ctl)(d,0x80,6,0x300|b[15],0x409,64,b)) {//Its name, in 16-bit letters
      len=MinI64(b[0],64);
      j=0;
      for (i=2;i+1<len && j<31;i+=2)
	if (' '<=b[i]<='~' && !b[i+1] && b[i]!='$$') name[j++]=b[i];
      name[j]=0;
    }
  }
  for (i=0;i<PAD_MAX;i++)
    if (pad_map[i].dev==d) {
      pads[i].id=id;
      StrCpy(pads[i].name,name);
      UsbLog("USB game controller %d, experimental: %04X:%04X %s, axes %02X, %d buttons\n",i+1,
	    id>>16,id&0xFFFF,name,pads[i].axes,pads[i].btn_n);
      pads[i].on=TRUE;
    }
  return TRUE;
}
