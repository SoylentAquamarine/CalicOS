U8 *BootPciT2()
{//Every PCI function with its BARs; for SATA (AHCI) controllers also the ports' state.
  I64 b,d,f,i,id,cls,bar,n=0;
  U32 *h;
  U8 *s=CAlloc(16384);
  CatPrint(s,"PCI:\n");
  for (b=0;b<256;b++)
    for (d=0;d<32;d++)
      for (f=0;f<8;f++) {
	id=PCIReadU32(b,d,f,0);
	if ((id&0xFFFF)!=0xFFFF && n<64 && StrLen(s)<15000) {
	  n++;
	  cls=PCIReadU32(b,d,f,8)>>8;
	  CatPrint(s,"  %02X:%02X.%d %04X:%04X class %06X BARs",b,d,f,id&0xFFFF,id>>16,cls);
	  for (i=0;i<6;i++)
	    CatPrint(s," %X",PCIReadU32(b,d,f,0x10+4*i));
	  CatPrint(s,"\n");
	  bar=PCIReadU32(b,d,f,0x10);
	  if ((cls>>8)==0x0200 && (id&0xFFFF)==0x10DE && bar && !(bar&1) && dev.uncached_alias) {
	    h=dev.uncached_alias+(bar&~0xF);	//NVIDIA (nForce) Ethernet: its registers, for a driver
	    for (i=0;i<128;i++) {
	      if (!(i&7)) CatPrint(s,"    %03X:",i*4);
	      CatPrint(s," %08X",h[i]);
	      if ((i&7)==7) CatPrint(s,"\n");
	    }
	  }
	  bar=PCIReadU32(b,d,f,0x24)&~0xF;
	  if (cls==0x010601 && bar && dev.uncached_alias) {
	    h=dev.uncached_alias+bar;
	    CatPrint(s,"    AHCI CAP %08X GHC %08X PI %08X\n",h[0],h[1],h[3]);
	    for (i=0;i<32;i++)
	      if (h[3]&(1<<i))
		CatPrint(s,"    port %d SSTS %08X SIG %08X CMD %08X\n",
		      i,h[(0x100+0x80*i+0x28)/4],h[(0x100+0x80*i+0x24)/4],h[(0x100+0x80*i+0x18)/4]);
	  }
	}
	if (!f && !(PCIReadU8(b,d,0,0xE)&0x80))
	  f=8;	//Not multi-function
      }
  return s;
}

"%s",BootPciT2;
