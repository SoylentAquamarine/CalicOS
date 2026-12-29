I64 v5_marks=0;

U0 V5DiagMark(I64 n,I64 hz)
{//The same stage code on a UEFI screen, for machines without a PC speaker
//(Macs): one square per call along the top, white for a normal tone, cyan
//for a high one, red for a low one, with n dots under it.
  U32 *f=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	46*sizeof(CMemE820),*fb;
  I64 x,y,x0,c=0xFFFFFF,p,i;
  if (f[0]!='TEFI') return;
  p=f[6];
  fb=f[2](U32 *);
  if (dev.uncached_alias) fb=(dev.uncached_alias+f[2])(U32 *);
  x0=16+v5_marks*24;
  v5_marks++;
  if (x0+16>f[4]) return;
  if (hz>1000) c=0x00FFFF;
  if (hz<500) c=0xFF0000;
  for (y=0;y<16;y++)
    for (x=0;x<16;x++)
      fb[(16+y)*p+x0+x]=c;
  for (i=0;i<n && i<15;i++)
    for (y=0;y<2;y++)
      for (x=0;x<2;x++)
	fb[(36+(i/5)*4+y)*p+x0+(i%5)*3+x]=c;
}

