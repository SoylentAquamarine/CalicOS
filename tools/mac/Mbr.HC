//Read the internal disk's MBR; MbrActive(FALSE) clears the active flags.
CHashExport *mbr_h=HashFind("AhciXfer0",Fs->hash_table,HTT_EXPORT_SYS_SYM);
Bool (*mbr_x)(U8 *buf,I64 blk,I64 cnt,Bool wr)=mbr_h->val;
U8 mbr_b[512];
U0 MbrShow()
{
  I64 i;
  "rd %d\n",(*mbr_x)(mbr_b,0,1,FALSE);
  for (i=0;i<4;i++)
    "p%d: %02X type %02X start %d\n",i,mbr_b[446+16*i],mbr_b[446+16*i+4],
	  *(mbr_b+446+16*i+8)(U32 *);
  "sig %02X%02X\n",mbr_b[510],mbr_b[511];
}
U0 MbrActive(Bool on)
{
  I64 i;
  (*mbr_x)(mbr_b,0,1,FALSE);
  if (mbr_b[510]!=0x55 || mbr_b[511]!=0xAA) {"no MBR\n"; return;}
  for (i=0;i<4;i++)
    if (mbr_b[446+16*i+4]) {
      if (on && i==0) mbr_b[446]=0x80;
      else mbr_b[446+16*i]=0;
    }
  "wr %d\n",(*mbr_x)(mbr_b,0,1,TRUE);
  MbrShow;
}
MbrShow;
