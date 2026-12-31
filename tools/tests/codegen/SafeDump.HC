//SafeDump.HC - the in-system half of tools/tests/codegen (docs/SQLITE-CALICO-C.md section 1.1).
//run.sh puts settings in front of it and vm.sh runs it as a job. It compiles the compiler to a
//file (set A) and every program in C:/Temp/SafeList.TXT in memory (set B), and writes the
//machine code and the addresses in it to C:/Temp/SafeDump.BIN, which compare.py reads.
//Nothing compiled here is called; #exe{} blocks and starting values of globals do run.
//
//Settings: SD_FULL 1: compile the kernel too. SD_PAD n: take n bytes of code heap before set B,
//so that code lands elsewhere (a test of the test).
//
//The dump is lines of text; after an "f" line with size>0 come that many raw bytes of code.
//  S kind addr size name   symbol of this task or a parent     (addr, size in hex and decimal)
//  F path                  the next records belong to this file
//  s kind addr size name   symbol the file made
//  f addr size name        a function the file made (size -1: declared, no code)
//  C errors warnings exception
//  END files

#define SD_MAX	0x4000000	//Dump buffer, 64 MB

U8 *sd_buf;
I64 sd_len=0;

U0 SdRaw(U8 *p,I64 n)
{//Append n bytes to the dump
  if (sd_len+n>SD_MAX) {
    SqSerial("SD-FULL\n");
    throw;
  }
  MemCpy(sd_buf+sd_len,p,n);
  sd_len+=n;
}

U0 SdOut(U8 *fmt,...)
{//Append formatted text to the dump
  U8 *s=StrPrintJoin(NULL,fmt,argc,argv);
  SdRaw(s,StrLen(s));
  Free(s);
}

U0 SdSym(U8 *tag,U8 *kind,U8 *addr,I64 size,U8 *name,U8 *member=NULL)
{//One address range that code may point into.
  if (!addr)
    return;
  if (size<1)
    size=1;
  if (member)
    SdOut("%s %s %X %d %s.%s\n",tag,kind,addr,size,name,member);
  else
    SdOut("%s %s %X %d %s\n",tag,kind,addr,size,name);
}

U0 SdTable(CHashTable *table,Bool own)
{//Symbols of one hash table. own: it is the compiled file's, so write its code too.
  I64 i,type,size;
  CHash *h;
  CHashFun *f;
  CHashGlblVar *g;
  CMemberLst *m;
  U8 *tag="S",*str;
  if (own)
    tag="s";
  for (i=0;i<=table->mask;i++) {
    h=table->body[i];
    while (h) {
      type=HashTypeNum(h);
      //Words, keywords, opcodes and registers are never pointed at by code.
      if (type<=HTt_FUN) {
	//The entry itself: calls to functions with no body yet go through it.
	SdSym(tag,"entry",h,MSize(h),h->str);
	//Its name: a lastclass default argument is the address of a class's name.
	SdSym(tag,"name",h->str,StrLen(h->str)+1,h->str);
	if (type==HTt_EXPORT_SYS_SYM)
	  SdSym(tag,"sys",h(CHashExport *)->val,1,h->str);
	else if (type==HTt_GLBL_VAR) {
	  g=h;
	  SdSym(tag,"glbl",g->data_addr,g->size,h->str);
	} else if (type==HTt_FUN) {
	  f=h;
	  size=-1;
	  if (f->dbg_info && f->exe_addr)
	    size=HashEntrySize(f);
	  if (own) {
	    SdOut("f %X %d %s\n",f->exe_addr,size,h->str);
	    if (size>0)
	      SdRaw(f->exe_addr,size);
	  }
	  if (!own || size<=0)
	    SdSym(tag,"fun",f->exe_addr,size,h->str);
	  //Static variables and default strings of the function live outside its code.
	  m=f->member_lst_and_root;
	  while (m) {
	    if (m->flags&MLF_STATIC && m->static_data)
	      SdSym(tag,"static",m->static_data,MSize(m->static_data),h->str,m->str);
	    //A call that leaves out a string argument passes the address of this string.
	    if (m->flags&MLF_STR_DFT_AVAILABLE && m->dft_val) {
	      str=m->dft_val;
	      SdSym(tag,"dft",str,StrLen(str)+1,h->str,m->str);
	    } else if (m->flags&MLF_DFT_AVAILABLE && m->dft_val>0x100000)
	      //Other defaults are worked out once, at the declaration: CDC *dc=gr.dc puts
	      //that pointer into every call that leaves dc out.
	      SdSym(tag,"dft",m->dft_val,1,h->str,m->str);
	    m=m->next;
	  }
	}
      }
      h=h->next;
    }
  }
}

U0 SdCompile(U8 *path)
{//In a task of its own, so the names go away with it: compile one file without running it.
  CCmpCtrl *cc=NULL;
  U8 *dir=StrNew(path),*name,*mc;
  I64 type,i,except=0;
  i=StrLen(dir)-1;
  while (i>0 && dir[i]!='/')
    i--;
  dir[i]=0;
  name=path+i+1;
  //A short line in the window title can hang the desktop (see SqTitle in Run.HC), and #exe{}
  //blocks put their line there.
  Fs->title_src=TTS_LOCKED_CONST;
  Cd(dir);
  try {
    cc=CmpCtrlNew(MStrPrint("#include \"%s\"",name),0,name);
    QueIns(cc,Fs->last_cc);
    Lex(cc);
    //ExeCmdLine's loop without the call.
    while (cc->token) {
      cc->flags&=~CCF_HAS_MISC_DATA;
      mc=LexStmt2Bin(cc,&type);
      if (mc!=INVALID_PTR && !(cc->flags&CCF_HAS_MISC_DATA))
	Free(mc);
    }
  } catch {
    except=Fs->except_ch;
    Fs->catch_except=TRUE;
  }
  if (cc) {
    SdTable(Fs->hash_table,TRUE);
    SdOut("C %d %d %X\n",cc->error_cnt,cc->warning_cnt,except);
    QueRem(cc);
    //cc isn't freed: after an error its state can't be trusted. The VM is thrown away.
  }
  Free(dir);
}

U0 SdSetB()
{//The symbols known before, then each file of the list.
  CHashTable *table=Fs->hash_table;
  CTask *t;
  U8 *list,*line,*next,path[256];
  I64 cnt=0;
  while (table) {
    SdTable(table,FALSE);
    table=table->next;
  }
  list=FileRead("C:/Temp/SafeList.TXT");
  line=list;
  while (*line) {
    next=line;
    while (*next && *next!='\n')
      next++;
    if (*next)
      *next++=0;
    if (*line) {
      SqSerial("SD-FILE %s\n",line);	//Before compiling: a hang shows its cause
      StrPrint(path,"C:%s",line);
      SdOut("F %s\n",line);
      t=Spawn(&SdCompile,path,"SafeDump file",,Fs);
      while (TaskValidate(t))
	Sleep(10);
      cnt++;
    }
    line=next;
  }
  SdOut("END %d\n",cnt);
  Free(list);
}

U0 SdKernel()
{//The kernel asks questions: type the answers into a terminal of its own, as SelfBuild.HC does.
  CTask *t=User;
  SqTitle(t);
  XTalk(t,"Cmp(\"/System/Kernel/Kernel\",\"C:/Temp/SafeK\",\"C:/Temp/SafeK.BIN\");\n"
	  "\nB\n0x20000\n\n\n\n");
  //Done when the terminal is back at its prompt. A wrong answer leaves it waiting: vm.sh's
  //time limit and screenshot show that.
  Sleep(2000);
  TaskWait(t,TRUE);
  if (TaskValidate(t))
    Kill(t);
}

U0 SdMain()
{
  //The compiler leaves gaps between a string and the next function as MAlloc gave them, so the
  //same compiler gives different bytes each time. Have MAlloc hand out zeros (the kernel's
  //HeapInit option, in memory only), the same in both runs.
  sys_heap_init_val=0;
  sys_heap_init_flag=TRUE;
  SqSerial("SD-SET-A\n");
  "Set A errors: %d\n",Cmp("/System/Compiler/Compiler","C:/Temp/SafeC","C:/Temp/SafeC");
  if (SD_FULL) {
    SqSerial("SD-KERNEL\n");
    SdKernel;
  }
  sd_buf=MAlloc(SD_MAX);
  if (SD_PAD)
    MAlloc(SD_PAD,Fs->code_heap);	//Kept until the VM stops
  SdSetB;
  FileWrite("C:/Temp/SafeDump.BIN",sd_buf,sd_len);
  SqSerial("SD-DUMP %d\n",sd_len);
  Free(sd_buf);
}

SdMain;;
