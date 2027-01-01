#help_index "Shutdown"
//Power.HC - what CalicOS knows of ACPI: switching the computer off, and its power button.
//See docs/SHUTDOWN.md. ShutDown.HC uses it.
//
//ACPI is the computer's own description of its power hardware, in tables the firmware leaves in
//memory. Only two things are read from it:
// - the FADT table: the ports of the PM1 registers
// - the DSDT table: the two numbers that mean "off" (the _S5_ package)
//Nothing of ACPI's program code (AML) is run. A computer whose tables can't be found or read is
//not switched off: the screen then says that it is safe to turn it off, as before.
//
//The power button: a short press sets a bit in the PM1 status register. PowerButton looks at it
//and clears it. The bit's interrupt (SCI, line 9) stays masked as the kernel left it, so nothing
//is raised that nobody handles. Holding the button for 4 seconds is the hardware's own hard off.

class CAcpi
{
  Bool	looked,found,s5,button;
  U8	*fadt,*dsdt;
  I64	pm1a_evt,pm1b_evt,evt_len,pm1a_cnt,pm1b_cnt,smi_cmd,enable,flags,slp_a,slp_b;
  U8	how[64];	//What was found, for people
};
CAcpi acpi;
MemSet(&acpi,0,sizeof(CAcpi));

U8 *PwKernel(U8 *name)
{//A name of the kernel that is in no header
  CHashExport *e=HashFind(name,adam_task->hash_table,HTT_EXPORT_SYS_SYM);
  if (e) return e->val;
  return NULL;
}

I64 PwU32(U8 *p,I64 off=0)
{
  U32 *q=p+off;
  return *q;
}

I64 PwU64(U8 *p,I64 off=0)
{
  I64 *q=p+off;
  return *q;
}

Bool PwSum(U8 *p,I64 len)
{//A table is good when all its bytes add up to 0
  I64 i,s=0;
  for (i=0;i<len;i++) s+=p[i];
  return !(s&0xFF);
}

Bool PwMapped(I64 a,I64 len)
{
  if (a<0x400 || len<0) return FALSE;
  return a+len<=mem_mapped_space(I64);
}

Bool PwFadtOk(U8 *p)
{
  I64 len;
  if (!PwMapped(p,116)) return FALSE;
  if (p[0]!='F' || p[1]!='A' || p[2]!='C' || p[3]!='P') return FALSE;
  len=PwU32(p,4);
  if (len<116 || len>1024 || !PwMapped(p,len)) return FALSE;
  return PwSum(p,len);
}

U8 *PwRsdp(I64 from,I64 to)
{//"RSD PTR " on a 16-byte boundary, with a good sum
  I64 a;
  U8 *p;
  for (a=from&~15;a+20<=to;a+=16) {
    p=a;
    if (PwU64(p)==0x2052545020445352 && PwSum(p,20)) return p;
  }
  return NULL;
}

U8 *PwFromRsdp(U8 *r)
{//The FADT in the list the RSDP points to
  U8 *t,*f;
  I64 i,n,len;
  if (r[15]>=2 && PwU64(r,24)) {	//XSDT: 64-bit addresses
    t=PwU64(r,24);
    if (PwMapped(t,36) && t[0]=='X') {
      len=PwU32(t,4);
      if (36<=len<0x10000 && PwMapped(t,len)) {
	n=(len-36)/8;
	for (i=0;i<n;i++) {
	  f=PwU64(t,36+8*i);
	  if (PwFadtOk(f)) return f;
	}
      }
    }
  }
  t=PwU32(r,16);
  if (PwMapped(t,36) && t[0]=='R') {
    len=PwU32(t,4);
    if (36<=len<0x10000 && PwMapped(t,len)) {
      n=(len-36)/4;
      for (i=0;i<n;i++) {
	f=PwU32(t,36+4*i);
	if (PwFadtOk(f)) return f;
      }
    }
  }
  return NULL;
}

U8 *PwScan()
{//Started by UEFI the pointer isn't in low memory. The firmware's memory map marks where the
//ACPI tables are (types 3 and 4): look there for the FADT itself. Only there: other reserved
//memory can be a device's registers.
  CMemE820 *m=PwKernel("MEM_E820");
  I64 a,end,n=0,base;
  U8 *p;
  if (!m) return NULL;
  while (m->type && n++<128) {
    base=m->base;
    if ((m->type==3 || m->type==4) && m->len<0x4000000 && PwMapped(base,m->len)) {
      end=base+m->len-116;
      for (a=base;a<=end;a++) {
	p=a;
	if (*p=='F' && PwFadtOk(p)) return p;
      }
    }
    m++;
  }
  return NULL;
}

Bool PwS5(U8 *d)
{//In the DSDT: Name(_S5_, Package(){a,b,..}). The numbers are written as a plain byte, or 0x0A and a byte.
  I64 len,i,k;
  U8 *p;
  if (!PwMapped(d,36)) return FALSE;
  len=PwU32(d,4);
  if (len<40 || len>0x400000 || !PwMapped(d,len)) return FALSE;
  for (i=36;i<len-12;i++) {
    p=d+i;
    if (p[0]=='_' && p[1]=='S' && p[2]=='5' && p[3]=='_' && p[4]==0x12 &&
	  (p[-1]==0x08 || p[-1]=='\\' && p[-2]==0x08)) {
      p+=5;
      k=*p>>6;		//The package's length takes 1 to 4 bytes
      p+=k+1;
      p++;		//How many numbers
      if (*p==0x0A) p++;
      acpi.slp_a=*p++&7;
      if (*p==0x0A) p++;
      acpi.slp_b=*p&7;
      return TRUE;
    }
  }
  return FALSE;
}

I64 PwGas(U8 *f,I64 off,I64 old)
{//A register's port. The newer 12-byte form is used only where the old field is empty, and only for ports
  I64 len=PwU32(f,4);
  if (old) return old;
  if (len>=off+12 && f[off]==1) return PwU64(f,off+4)&0xFFFF;
  return 0;
}

public Bool PowerLook()
{//Find the tables, once. TRUE: the computer can be switched off from here.
  U8 *r=NULL,*f;
  I64 ebda;
  U16 *w=0x40E;
  if (acpi.looked) return acpi.s5;
  acpi.looked=TRUE;
  StrCpy(acpi.how,"no ACPI tables found");
  try {
    ebda=*w<<4;
    if (0x80000<=ebda<0xA0000) r=PwRsdp(ebda,ebda+1024);
    if (!r) r=PwRsdp(0xE0000,0x100000);
    f=NULL;
    if (r) f=PwFromRsdp(r);
    if (!f) f=PwScan;
    if (f) {
      acpi.fadt=f;
      acpi.found=TRUE;
      acpi.dsdt=PwU32(f,40);
      if (PwU32(f,4)>=148 && PwU64(f,140)) acpi.dsdt=PwU64(f,140);
      acpi.smi_cmd=PwU32(f,48);
      acpi.enable=f[52];
      acpi.pm1a_evt=PwGas(f,148,PwU32(f,56));
      acpi.pm1b_evt=PwGas(f,160,PwU32(f,60));
      acpi.pm1a_cnt=PwGas(f,172,PwU32(f,64));
      acpi.pm1b_cnt=PwGas(f,184,PwU32(f,68));
      acpi.evt_len=f[88];
      acpi.flags=PwU32(f,112);
      if (acpi.flags&1<<20)
	StrCpy(acpi.how,"ACPI without the PM1 registers (hardware-reduced)");
      else if (!acpi.pm1a_cnt || acpi.pm1a_cnt>0xFFFF)
	StrCpy(acpi.how,"ACPI without a PM1 port");
      else {
	acpi.s5=PwS5(acpi.dsdt);
	//Bit 4 set: the button isn't a fixed one, it needs ACPI's program code
	if (acpi.pm1a_evt && acpi.evt_len>=4 && !(acpi.flags&1<<4)) acpi.button=TRUE;
	StrPrint(acpi.how,"ACPI: PM1 port %X, off %d, button %d",acpi.pm1a_cnt,acpi.s5,acpi.button);
      }
    }
  } catch
    Fs->catch_except=TRUE;
  return acpi.s5;
}

Bool PwAcpiMode()
{//SCI_EN: ACPI, not the firmware, looks after the power hardware
  if (!acpi.found || !acpi.pm1a_cnt) return FALSE;
  return InU16(acpi.pm1a_cnt)&1;
}

public Bool PowerOff()
{//Switch the computer off, now. Nothing is saved here: that is ShutDown's work.
//It comes back with FALSE when the computer is still on two seconds later.
  I64 i;
  if (!PowerLook) return FALSE;
  if (mp_cnt>1) MPHalt;
  PUSHFD
  CLI
  if (!PwAcpiMode && acpi.smi_cmd && acpi.smi_cmd<=0xFFFF && acpi.enable) {
    OutU8(acpi.smi_cmd,acpi.enable);	//Ask the firmware to hand over
    for (i=0;i<300 && !PwAcpiMode;i++) Busy(1000);
  }
  OutU16(acpi.pm1a_cnt,InU16(acpi.pm1a_cnt)&~0x3C00|acpi.slp_a<<10|0x2000);
  if (acpi.pm1b_cnt)
    OutU16(acpi.pm1b_cnt,InU16(acpi.pm1b_cnt)&~0x3C00|acpi.slp_b<<10|0x2000);
  Busy(2000000);
  POPFD
  return FALSE;
}

Bool pw_btn_on=FALSE;

public Bool PowerButtonOn()
{//Begin to look at the power button. FALSE: this computer's button can't be read here.
  I64 en,i;
  PowerLook;
  if (!acpi.button) return FALSE;
  if (!PwAcpiMode && acpi.smi_cmd && acpi.smi_cmd<=0xFFFF && acpi.enable) {
    //The firmware still looks after the power hardware, and a press would switch off at once or
    //do nothing. Ask it to hand over, as every ACPI system does at its start.
    OutU8(acpi.smi_cmd,acpi.enable);
    for (i=0;i<30 && !PwAcpiMode;i++) Sleep(10);
  }
  if (!PwAcpiMode) return FALSE;
  if (!(InU8(0xA1)&2)) return FALSE;	//Line 9 is open: someone else handles ACPI's interrupt
  en=acpi.pm1a_evt+acpi.evt_len/2;
  OutU16(acpi.pm1a_evt,0x100);		//Forget a press from before
  OutU16(en,InU16(en)|0x100);		//Some hardware notes a press only when this is set
  if (acpi.pm1b_evt) {
    OutU16(acpi.pm1b_evt,0x100);
    OutU16(acpi.pm1b_evt+acpi.evt_len/2,InU16(acpi.pm1b_evt+acpi.evt_len/2)|0x100);
  }
  pw_btn_on=TRUE;
  return TRUE;
}

public Bool PowerButton()
{//Was the power button pressed since the last look?
  Bool res=FALSE;
  if (!pw_btn_on) return FALSE;
  if (InU16(acpi.pm1a_evt)&0x100) {
    OutU16(acpi.pm1a_evt,0x100);
    res=TRUE;
  }
  if (acpi.pm1b_evt) {
    if (InU16(acpi.pm1b_evt)&0x100) {
      OutU16(acpi.pm1b_evt,0x100);
      res=TRUE;
    }
  }
  return res;
}

public U0 PowerRep()
{//What was found
  PowerLook;
  "%s\n",acpi.how;
  if (acpi.found)
    "ACPI mode %d, button watched %d, PM1 event port %X\n",PwAcpiMode,pw_btn_on,acpi.pm1a_evt;
}
