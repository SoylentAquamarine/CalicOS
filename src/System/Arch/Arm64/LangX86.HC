//LangTest on x86-64, into a file. tools/arm64/run.sh compares it with ARM64's.
U8 *tx_buf=MAlloc(0x10000);
I64 tx_len=0;

U0 TPut(U8 ch)
{
  if (tx_len<0x10000)
    tx_buf[tx_len++]=ch;
}

#include "::/System/Arch/Arm64/LangTest"

LangTest;
FileWrite("::/Temp/LangX86.TXT",tx_buf,tx_len);
Free(tx_buf);;
