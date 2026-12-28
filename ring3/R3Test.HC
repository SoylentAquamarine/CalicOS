//R3Test.HC - programs for the ring 3 prototype (R3.HC), written by hand in machine code.
//Each line: what it does, and what R3Run should give back.

//hello: write(1,"hello from ring 3\n",18); exit(42)                      -> prints, 42
U8 r3t_hello[54]={0x48,0x8D,0x35,0x1D,0,0,0, 0xBF,1,0,0,0, 0xBA,18,0,0,0, 0xB8,1,0,0,0, 0x0F,0x05,
	0xBF,42,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05,
	'h','e','l','l','o',' ','f','r','o','m',' ','r','i','n','g',' ','3','\n'};
//read kernel memory: mov rax,[0x100000]                                  -> fault 14
U8 r3t_kread[8]={0x48,0x8B,0x04,0x25,0x00,0x00,0x10,0x00};
//cli (ring 0 only)                                                       -> fault 13
U8 r3t_cli[1]={0xFA};
//ud2                                                                     -> fault 6
U8 r3t_ud2[2]={0x0F,0x0B};
//xor ecx,ecx; div ecx                                                    -> fault 0
U8 r3t_div0[4]={0x31,0xC9,0xF7,0xF1};
//write(1,0x100000,5) (kernel address); exit(result) (mov rdi,rax)       -> -14
U8 r3t_badptr[32]={0xBF,1,0,0,0, 0xBE,0x00,0x00,0x10,0x00, 0xBA,5,0,0,0, 0xB8,1,0,0,0, 0x0F,0x05,
	0x48,0x89,0xC7, 0xB8,60,0,0,0, 0x0F,0x05};
//mov rax,0x8000000000; mov byte [rax],1 (its own code is read-only)      -> fault 14
U8 r3t_codewr[13]={0x48,0xB8,0,0,0,0,0x80,0,0,0, 0xC6,0x00,0x01};
//syscall 999; exit(result)                                               -> -38
U8 r3t_nosys[17]={0xB8,0xE7,0x03,0,0, 0x0F,0x05, 0x48,0x89,0xC7, 0xB8,60,0,0,0, 0x0F,0x05};

U0 R3T(U8 *name,U8 *code,I64 len,I64 want)
{
  I64 r=R3Run(code,len);
  if (r==want)
    "R3T %-8s ok   (%d)\n",name,r;
  else
    "R3T %-8s FAIL (got %d, want %d)\n",name,r,want;
}

U0 R3TestAll()
{
  R3T("hello",r3t_hello,sizeof(r3t_hello),42);
  R3T("kread",r3t_kread,sizeof(r3t_kread),-1);
  R3T("cli",r3t_cli,sizeof(r3t_cli),-1);
  R3T("ud2",r3t_ud2,sizeof(r3t_ud2),-1);
  R3T("div0",r3t_div0,sizeof(r3t_div0),-1);
  R3T("badptr",r3t_badptr,sizeof(r3t_badptr),-14);
  R3T("codewr",r3t_codewr,sizeof(r3t_codewr),-1);
  R3T("nosys",r3t_nosys,sizeof(r3t_nosys),-38);
  "R3T done\n";
}

//spin: a jump to itself (loops for ever, never makes a system call)
U8 r3t_spin[2]={0xEB,0xFE};

U0 R3TestSpin()
{//Without preemption the Sleep below never returns on this processor
  CR3Proc *p=R3Spawn(r3t_spin,sizeof(r3t_spin),"Spin",Gs->num);
  I64 t,r;
  Sleep(300);
  t=p->ticks;
  R3Stop(p);
  r=R3Wait(p,2000);
  if (r==-2 && t>0)
    "R3T spin     ok   (stopped, %d ticks taken from it)\n",t;
  else
    "R3T spin     FAIL (got %d, %d ticks)\n",r,t;
}

U0 R3TestThree()
{//Three programs at once on this processor
  CR3Proc *a=R3Spawn(r3t_hello,sizeof(r3t_hello),"Hello1",Gs->num),
	*b=R3Spawn(r3t_hello,sizeof(r3t_hello),"Hello2",Gs->num),
	*c=R3Spawn(r3t_hello,sizeof(r3t_hello),"Hello3",Gs->num);
  I64 r=R3Wait(a,2000)+R3Wait(b,2000)+R3Wait(c,2000);
  if (r==126)
    "R3T three    ok\n";
  else
    "R3T three    FAIL (sum %d)\n",r;
}

U0 R3TestMore()
{
  R3TestSpin;
  R3TestThree;
  "R3T more done\n";
}

//Hostile: load FS and GS with the ring 3 data segment (their bases become 0), count down 2^28
//(timer ticks land meanwhile), then hello                                -> prints, 42
U8 r3t_fsbad[70]={0xB8,0x73,0,0,0, 0x8E,0xE0, 0x8E,0xE8, 0xB9,0,0,0,0x10, 0xE2,0xFE,
	0x48,0x8D,0x35,0x1D,0,0,0, 0xBF,1,0,0,0, 0xBA,18,0,0,0, 0xB8,1,0,0,0, 0x0F,0x05,
	0xBF,42,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05,
	'h','e','l','l','o',' ','f','r','o','m',' ','r','i','n','g',' ','3','\n'};
//FS and GS broken, then ud2                                              -> fault 6
U8 r3t_fsud2[11]={0xB8,0x73,0,0,0, 0x8E,0xE0, 0x8E,0xE8, 0x0F,0x0B};
//Trap flag on (single step)                                              -> fault 1
U8 r3t_tf[12]={0x9C, 0x48,0x81,0x0C,0x24,0x00,0x01,0x00,0x00, 0x9D, 0x90,0x90};
//int3 (its gate is ring 0 only)                                          -> fault 13
U8 r3t_int3[1]={0xCC};

U0 R3TestHostile()
{
  R3T("fsbad",r3t_fsbad,sizeof(r3t_fsbad),42);
  R3T("fsud2",r3t_fsud2,sizeof(r3t_fsud2),-1);
  R3T("tf",r3t_tf,sizeof(r3t_tf),-1);
  R3T("int3",r3t_int3,sizeof(r3t_int3),-1);
  "R3T hostile done\n";
}

//Run code on its stack: sub rsp,16; mov byte [rsp],0xC3 (ret); call rsp; exit(7)
//No-execute stack -> fault 14. (Without it the ret runs and the result is 7.)
U8 r3t_stkexec[22]={0x48,0x83,0xEC,0x10, 0xC6,0x04,0x24,0xC3, 0xFF,0xD4,
	0xBF,7,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05};

U0 R3TestNx()
{
  "r3_nx %d\n",r3_nx!=0;
  R3T("stkexec",r3t_stkexec,sizeof(r3t_stkexec),-1);
}
