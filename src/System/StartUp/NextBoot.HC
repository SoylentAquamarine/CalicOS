#help_index "Info;Boot"
//NextBoot.HC - start another system that is on this computer, once.
//
//  BootEntries;		//What the firmware can start. Each has a number and a name
//  BootOnce("Arch Linux");	//Restart into it. The start after that is CalicOS again
//  BootOnce("00A0");		//The same by its number
//
//CalicOS can't ask the firmware while it runs. Our start-up loader (Boot/UEFI/LdrNext.HC) writes the list at
//every start, and follows the note we leave. It deletes the note first, so it is good for one start. Both are
//in C:/etc, where no program in ring 3 gets at them. Not on Apple computers, and not with a BIOS start.

#define NB_NOTE	"C:/etc/NEXTBOOT.TXT"
#define NB_LIST	"C:/etc/BOOTLIST.TXT"

U8 *NextBootFind(U8 *which,I64 *_cnt)
{//The line "00A0 Arch Linux" for a number or a name. Free it. NULL: none, or more than one. NULL for which: show all
  U8 *list,*p,*q,*res=NULL;
  I64 n=0;
  *_cnt=-1;
  if (!FileFind(NB_LIST) || !(list=FileRead(NB_LIST))) return NULL;
  p=list;
  while (*p) {
    for (q=p;*q && *q!='\n';q++);
    if (*q) *q++=0;
    if (StrLen(p)>7 && p[1]==' ' && p[6]==' ') {
      if (!which) {
	"%$$Q",p+2;
	if (*p=='*') "\n";
	else "  (only when asked for)\n";
	n++;
      } else if (!StrICmp(p+7,which) || StrLen(which)==4 && !StrNICmp(p+2,which,4)) {
	n++;
	Free(res);
	res=StrNew(p+2);
      }
    }
    p=q;
  }
  Free(list);
  *_cnt=n;
  if (n!=1) {
    Free(res);
    res=NULL;
  }
  return res;
}

public I64 BootEntries()
{//Show what this computer can start. Returns how many.
  I64 n;
  NextBootFind(NULL,&n);
  if (n<0) "There is no list. It needs a start with UEFI and this version's loader, and not an Apple computer.\n";
  return n;
}

public Bool BootOnce(U8 *which)
{//Restart into another system, once. which: its name or its number, see BootEntries. FALSE: nothing happens.
  I64 n,size;
  U8 *line,*back=NULL;
  Bool ok=FALSE;
  if (!which || !*which) return FALSE;
  line=NextBootFind(which,&n);
  if (!line) {
    if (n<0) BootEntries;
    else if (n) "%d entries have this name. Take the number.\n",n;
    else "There is no such entry. See BootEntries;\n";
    return FALSE;
  }
  size=StrLen(line);
  FileWrite(NB_NOTE,line,size);
  if (FileFind(NB_NOTE)) back=FileRead(NB_NOTE);
  if (back && !StrCmp(back,line)) ok=TRUE;
  Free(back);
  if (ok) {
    LogPut(LP_START,LL_NOTE,"Restarting for another system, once");
    "Restarting: %$$Q\n",line;
  } else {
    Del(NB_NOTE);
    "The note for the loader can't be written.\n";
  }
  Free(line);
  if (ok) Reboot;
  return ok;
}

U0 NextBootLeft()
{//At the start. The loader deletes the note before it follows it. Is it still there, the loader is an old one
//or couldn't delete it. It mustn't work some day later, when nobody expects it
  if (FileFind(NB_NOTE)) {
    Del(NB_NOTE);
    LogPut(LP_START,LL_NOTE,"The loader didn't follow the note for another system");
  }
}
