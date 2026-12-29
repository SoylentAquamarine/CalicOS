//EspTool.HC - read and write blocks of the HP NVMe's EFI partition (FAT16, which TempleOS
//cannot mount) over SSH, for tools/hp/esp-update.sh. Every access is checked to stay inside
//the partition, and every write is read back and compared.
//  ExeFile("C:/Home/EspTool.HC");  EspDump(0,8);  EspWrite(5,"00ff...");  EspSha(0,300);

//The kernel's NVMe transport, found in Adam's symbol table (found as in NvInstall.HC; an extern for it in a user
//task can go stale and then hides the real one: exception UndefExt).
I64 EspSym(U8 *name)
{//Kernel functions are export symbols (HTT_EXPORT_SYS_SYM), as in NvInstall.HC.
  CHashExport *e=HashFind(name,Fs->hash_table,HTT_EXPORT_SYS_SYM);
  if (e)
    return e->val;
  return 0;
}
Bool (*esp_xfer)(U8 *buf,I64 blk,I64 cnt,Bool wr)=EspSym("NVKXfer");

#define ESP_START	54687744	//MBR entry 3, type 0xEF
#define ESP_BLKS	65536

U8 *esp_buf=MAlloc(16*512),*esp_chk=MAlloc(16*512);

Bool EspIn(I64 blk,I64 n)
{
  if (!esp_xfer) {
    "NO NVKXfer\n";
    return FALSE;
  }
  if (blk<0 || n<1 || n>16 || blk+n>ESP_BLKS) {
    "OUTSIDE ESP %d %d\n",blk,n;
    return FALSE;
  }
  return TRUE;
}

public U0 EspDump(I64 blk,I64 n)
{//Hex of n blocks, one line per block.
  I64 i,j;
  for (i=0;i<n;i++) {
    if (!EspIn(blk+i,1) || !(*esp_xfer)(esp_buf,ESP_START+blk+i,1,FALSE)) {
      "READ FAILED %d\n",blk+i;
      return;
    }
    "B%d:",blk+i;
    for (j=0;j<512;j++)
      "%02x",esp_buf[j];
    "\n";
  }
}

I64 EspHex(U8 c)
{
  if (c>='a') return c-'a'+10;
  return c-'0';
}

public U0 EspWrite(I64 blk,U8 *hex)
{//Write whole blocks given as hex, read them back, compare.
  I64 n=StrLen(hex)/2,i;
  if (n%512 || !EspIn(blk,n/512)) {
    "BAD WRITE %d %d\n",blk,n;
    return;
  }
  for (i=0;i<n;i++)
    esp_buf[i]=EspHex(hex[2*i])<<4|EspHex(hex[2*i+1]);
  if (!(*esp_xfer)(esp_buf,ESP_START+blk,n/512,TRUE) ||
	!(*esp_xfer)(esp_chk,ESP_START+blk,n/512,FALSE) || MemCmp(esp_buf,esp_chk,n)) {
    "WRITE FAILED %d\n",blk;
    return;
  }
  "ok %d\n",blk;
}

public U0 EspZero(I64 blk,I64 n)
{//Zero n blocks (any count), checked.
  I64 k;
  MemSet(esp_buf,0,16*512);
  while (n>0) {
    k=n;
    if (k>16) k=16;
    if (!EspIn(blk,k) || !(*esp_xfer)(esp_buf,ESP_START+blk,k,TRUE) ||
	  !(*esp_xfer)(esp_chk,ESP_START+blk,k,FALSE) || MemCmp(esp_buf,esp_chk,k*512)) {
      "ZERO FAILED %d\n",blk;
      return;
    }
    blk+=k;
    n-=k;
  }
  "ok zero\n";
}

public U0 EspSha(I64 blk,I64 n)
{//SHA-256 of n blocks (ssh/Crypto.HC's Sha256).
  U8 *b=MAlloc(n*512),h[32];
  I64 i;
  for (i=0;i<n;i++)
    if (!EspIn(blk+i,1) || !(*esp_xfer)(b+i*512,ESP_START+blk+i,1,FALSE)) {
      "READ FAILED %d\n",blk+i;
      Free(b);
      return;
    }
  Sha256(b,n*512,h);
  for (i=0;i<32;i++)
    "%02x",h[i];
  "\n";
  Free(b);
}
