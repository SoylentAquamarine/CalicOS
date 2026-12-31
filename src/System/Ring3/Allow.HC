//Allow.HC - what a program in ring 3 may do beyond its own window (docs/PROTECTION.md, "Programs ask").
//Its source says what it needs: #needs network "to fetch the forecast". That gives nothing yet. The
//first time it wants it, the system asks the person. A yes belongs to exactly these sources: the
//compiler hands over everything it took in, and the checksum of all that is what is written down.
#define R3_ALLOWED	"::/etc/allowed.txt"	//what checksum date program
#define R3_NEEDS	"network\0"		//As in Lex.HC
#define R3A_NETWORK	0
#define R3_NOES_MAX	3
I64 r3_allow_gen=0;	//Goes up when someone takes a yes back

U0 R3Hash(CR3Win *w,U8 *src)
{//The checksum of all sources, with their names from the program's folder on
  CSha256 c;
  CCmpNote *n;
  U8 *abs=FileNameAbs(src),sum[32];
  I64 i,dir=0;
  if (StrLastOcc(abs,"/")) dir=StrLastOcc(abs,"/")-abs;
  Sha256Init(&c);
  Sha256Upd(&c,w->prog,StrLen(w->prog)+1);
  for (n=w->notes;n;n=n->next)
    if (!n->type) {
      Sha256Upd(&c,n->name+dir,StrLen(n->name+dir)+1);
      Sha256Upd(&c,&n->size,sizeof(I64));
      Sha256Upd(&c,n->text,n->size);
    }
  Sha256Fin(&c,sum);
  for (i=0;i<32;i++) StrPrint(w->hash+2*i,"%02X",sum[i]);
  Free(abs);
}

U8 *R3Plain(U8 *st,I64 max)
{//Only letters that can't be a command or spoil the question. Free it
  U8 *res=CAlloc(max+1);
  I64 i;
  for (i=0;i<max && st[i];i++)
    if ('A'<=st[i]<='Z' || 'a'<=st[i]<='z' || '0'<=st[i]<='9' || StrOcc(" .,:;!?'()/+-_",st[i])) res[i]=st[i];
    else res[i]=' ';
  return res;
}

I64 R3AskPerson(CR3Win *w,U8 *what,U8 *why)
{//0 no, 1 this time, 2 always
  U8 *name=R3Plain(w->prog,40),*reason=R3Plain(why,100);
  CDoc *doc;
  I64 res,t0;
  Bool again;
  do {
    doc=DocNew;
    doc->flags|=DOCF_ESC_CANCELS;
    StrCpy(doc->filename.name,"Permission");
    DocPrint(doc,"\n $$RED$$%s$$FG$$ wants to use the $$RED$$%s$$FG$$.\n\n It says: %s\n\n",name,what,reason);
    DocPrint(doc,"$$CM,2,1$$$$BT,\"Don't allow\",LE=0,RE=0$$");	//First, so Enter and Space mean no
    DocPrint(doc,"$$CM,4,0$$$$BT,\"Allow once\",LE=1,RE=1$$");
    DocPrint(doc,"$$CM,4,0$$$$BT,\"Always allow\",LE=2,RE=2$$\n\n");
    t0=cnts.jiffies;
    res=PopUpMenu(doc);
    DocDel(doc);
    again=res>0 && cnts.jiffies-t0<JIFFY_FREQ*7/10;	//That click was meant for something else
  } while (again);
  Free(name);
  Free(reason);
  if (res!=1 && res!=2) res=0;
  return res;
}

U0 R3AllowPut(CR3Win *w,U8 *what)
{//Write it down
  U8 *old=NULL,*name=R3Plain(w->prog,60),*st;
  if (FileFind(R3_ALLOWED)) old=FileRead(R3_ALLOWED);
  if (!old) old=StrNew("");
  st=MStrPrint("%s%s %s %D %s\n",old,what,w->hash,Now,name);
  FileWrite(R3_ALLOWED,st,StrLen(st));
  Free(st);
  Free(name);
  Free(old);
}

Bool R3AllowGet(CR3Win *w,U8 *what)
{//Did someone say always?
  U8 *all=NULL,*line=MStrPrint("%s %s ",what,w->hash),*st;
  I64 n=StrLen(line);
  Bool res=FALSE;
  if (FileFind(R3_ALLOWED)) all=FileRead(R3_ALLOWED);
  if (all)
    for (st=all;*st;) {
      if (!StrNCmp(st,line,n)) res=TRUE;
      while (*st && *st!='\n') st++;
      if (*st) st++;
    }
  Free(all);
  Free(line);
  return res;
}

Bool R3May(CR3Proc *p,I64 num)
{//May it? Asks if nobody has answered yet. Afterwards its memory needs R3Arm
  CR3Win *w=p->win;
  CCmpNote *n;
  U8 *what=LstSub(num,R3_NEEDS);
  I64 res;
  if (w->gen!=r3_allow_gen) {
    w->gen=r3_allow_gen;
    w->allow=0;
  }
  if (Bt(&w->allow,num)) return TRUE;
  for (n=w->notes;n && !(n->type==1 && !StrCmp(n->name,what));n=n->next);
  if (!n) return FALSE;			//Its source doesn't say so
  if (!R3AllowGet(w,what)) {
    if (w->noes>=R3_NOES_MAX || Fs!=sys_focus_task) return FALSE;	//Nobody there to ask
    res=R3AskPerson(w,what,n->text);
    if (!res) {
      w->noes++;
      return FALSE;
    }
    if (res==2) R3AllowPut(w,what);
  }
  Bts(&w->allow,num);
  return TRUE;
}

#include "::/System/Ring3/AllowWin"

//================================ The network
//Its functions are looked for by name: without the network, ring 3 still works.
class CR3Conn	//A program's connection
{
  CTask	*task;
  I64	task_num,h;
};
#define R3_CONNS	32
CR3Conn r3_conns[R3_CONNS];
MemSet(r3_conns,0,sizeof(r3_conns));

I64 R3Fun(U8 *name)
{//Where a function of the system is, or 0
  CHashFun *f=HashFind(name,adam_task->hash_table,HTT_FUN);
  if (!f || Bt(&f->flags,Cf_EXTERN)) return 0;
  return f->exe_addr;
}

U0 R3NetEnd(CTask *task)
{//Close what this task has open, and what tasks left that are gone
  U0 (*fp)(I64 h);
  CR3Conn *c;
  I64 i;
  fp=R3Fun("TCPAbort");
  for (i=0;i<R3_CONNS;i++) {
    c=&r3_conns[i];
    if (c->task && (c->task==task || !TaskValidate(c->task) || c->task->task_num!=c->task_num)) {
      if (fp && c->h>=0) (*fp)(c->h);
      c->task=NULL;
    }
  }
}

CR3Conn *R3Conn(I64 num)
{//One of its own, or NULL
  if (!(0<=num<R3_CONNS) || r3_conns[num].task!=Fs || r3_conns[num].h<0) return NULL;
  return &r3_conns[num];
}

I64 R3Net(CR3Proc *p,I64 what,I64 user)
{
  CR3Net io;
  CR3Conn *c;
  I64 (*fl)(U8 *name,I64 *_reason);
  I64 (*fc)(U8 *name,I64 port,I64 ms);
  I64 (*fd)(I64 h,U8 *data,I64 len,I64 ms);
  U0 (*fe)(I64 h);
  U8 *(*fw)(I64 h);
  U8 *buf,*st;
  I64 i,n,res=R3_EFAULT;
  if (!R3UserOk(p,user,sizeof(CR3Net))) return R3_EFAULT;
  MemCpy(&io,user,sizeof(CR3Net));
  if (what==R3N_ERROR) {	//Only asking why doesn't bother anyone
    if (!Bt(&p->win(CR3Win *)->allow,R3A_NETWORK)) return R3_EACCES;
  } else if (!R3May(p,R3A_NETWORK)) return R3_EACCES;
  io.ms=ClampI64(io.ms,0,20000);
  switch (what) {
    case R3N_ASK:
      return 0;
    case R3N_LOOKUP:
      if (!(fl=R3Fun("NetLookup"))) return 0;
      if (!(st=R3Copy(p,io.buf,255))) return R3_EFAULT;
      res=(*fl)(st,NULL);
      Free(st);
      break;
    case R3N_CONNECT:
      if (!(fc=R3Fun("TCPConnect"))) return -1;
      if (!(1<=io.port<=65535) || !(st=R3Copy(p,io.buf,255))) return R3_EFAULT;
      R3NetEnd(NULL);
      n=0;
      c=NULL;
      for (i=0;i<R3_CONNS;i++)
	if (r3_conns[i].task==Fs) n++;
	else if (!r3_conns[i].task && !c) c=&r3_conns[i];
      res=-1;
      if (c && n<R3N_MAX) {
	c->h=-1;	//The place is taken while it waits
	c->task_num=Fs->task_num;
	c->task=Fs;
	c->h=(*fc)(st,io.port,io.ms);
	if (c->h<0) c->task=NULL;
	else res=c-r3_conns;
      }
      Free(st);
      break;
    case R3N_SEND:
    case R3N_RECV:
      if (!(c=R3Conn(io.num))) return -1;
      if (!(0<io.size<=0x10000)) return R3_EFAULT;
      R3Arm(p);
      if (!R3UserOk(p,io.buf,io.size,what==R3N_RECV)) return R3_EFAULT;
      buf=MAlloc(io.size);
      if (what==R3N_SEND) {
	MemCpy(buf,io.buf,io.size);
	fd=R3Fun("TCPSend");
	res=(*fd)(c->h,buf,io.size,io.ms);
      } else {
	fd=R3Fun("TCPRecv");
	res=(*fd)(c->h,buf,io.size,io.ms);
	if (res>0) {
	  R3Arm(p);
	  MemCpy(io.buf,buf,res);
	} else if (res<0) {
	  fw=R3Fun("TCPError");
	  st=(*fw)(c->h);
	  if (!*st) res=R3N_NONE;	//Only nothing yet
	}
      }
      Free(buf);
      break;
    case R3N_ERROR:	//Without a connection of its own: the last one that failed
      if (!(fw=R3Fun("TCPError"))) st="The network isn't there.";
      else if (c=R3Conn(io.num)) st=(*fw)(c->h);
      else st=(*fw)(-1);
      if (!(0<io.size<=1000)) return R3_EFAULT;
      R3Arm(p);
      if (!R3UserOk(p,io.buf,io.size,TRUE)) return R3_EFAULT;
      for (i=0;i<io.size-1 && st[i];i++) io.buf[i]=st[i];
      io.buf[i]=0;
      res=0;
      break;
    case R3N_CLOSE:
      if (!(c=R3Conn(io.num))) return -1;
      fe=R3Fun("TCPClose");
      (*fe)(c->h);
      c->task=NULL;
      res=0;
      break;
  }
  return res;
}
;
