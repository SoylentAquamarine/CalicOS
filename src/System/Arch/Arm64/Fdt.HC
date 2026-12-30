/*The device tree: the board's description of itself, passed to BootMain.
Numbers in it are big endian. Format: devicetree.org, chapter 5.*/

#define FDT_MAGIC	0xD00DFEED
#define FDT_NODE	1
#define FDT_NODE_END	2
#define FDT_PROP	3
#define FDT_NOP		4

I64 FdtU32(U8 *p)
{
  return p[0]<<24|p[1]<<16|p[2]<<8|p[3];
}

I64 FdtU64(U8 *p)
{
  return FdtU32(p)<<32|FdtU32(p+4);
}

Bool StrStart(U8 *st,U8 *start)
{//Does st begin with start?
  while (*start)
    if (*st++!=*start++)
      return FALSE;
  return TRUE;
}

Bool FdtMem(U8 *fdt,I64 *_base,I64 *_size)
{/*The first piece of memory. Takes for granted that addresses and sizes have
64 bits at the top of the tree, as they have on virt.*/
  U8 *p,*end,*strs;
  I64 what,len,depth=0,in_mem=0;
  if (FdtU32(fdt)!=FDT_MAGIC)
    return FALSE;
  end=fdt+FdtU32(fdt+4);
  p=fdt+FdtU32(fdt+8);
  strs=fdt+FdtU32(fdt+12);
  while (p<end) {
    what=FdtU32(p);
    p+=4;
    switch (what) {
      case FDT_NODE:
	depth++;
	if (depth==2 && StrStart(p,"memory@"))
	  in_mem=depth;
	p+=(StrLen(p)+4)&~3;
	break;
      case FDT_NODE_END:
	if (depth==in_mem)
	  in_mem=0;
	depth--;
	break;
      case FDT_PROP:
	len=FdtU32(p);
	if (in_mem==depth && len>=16 && StrStart(strs+FdtU32(p+4),"reg")) {
	  *_base=FdtU64(p+8);
	  *_size=FdtU64(p+16);
	  return TRUE;
	}
	p+=8+((len+3)&~3);
	break;
      case FDT_NOP:
	break;
      default:
	return FALSE;
    }
  }
  return FALSE;
}
