//The log, from a program in ring 3. What arrived is looked at by log_vm.py programs
Log("plain %d",7);
Log("a fake\n2026-01-01 00:00:00 1 1.000 1 error usb Usb second line");
U8 *big=MAlloc(5001);
MemSet(big,'L',5000);
big[5000]=0;
Log("%s",big);
if (R3Sys(R3S_LOG,0x100000,50)>=0) "BAD: the kernel's memory\n";
if (R3Sys(R3S_LOG,0x7FFFFFFFFFFFFFF0,50)>=0) "BAD: an address that isn't there\n";
if (R3Sys(R3S_LOG,big,-5)<0) "BAD: below 0 is an empty line\n";
I64 i,took=0;
U8 st[64];
for (i=0;i<20000;i++) {//Each one different: the same line again would only be counted
  StrPrint(st,"%05d flood flood",i);
  if (R3Sys(R3S_LOG,st,17)==1) took++;
}
if (took>100) "BAD: it took %d\n",took;
"end\n";
;
