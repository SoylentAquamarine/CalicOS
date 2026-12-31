U0 BgtRename(CBgtEntry *e,U8 *old,U8 *name)
{
  if (!StrCmp(e->credit,old)) {
    Free(e->credit);
    e->credit=StrNew(name);
  }
  if (!StrCmp(e->debit,old)) {
    Free(e->debit);
    e->debit=StrNew(name);
  }
}

U0 BgtAccounts()
{
  I64 action,color,i;
  U8 *old=NULL,*name=NULL;
  CHashTable *table;
  CHashGeneric *h;
  CBgtEntry *e;
  CBgtTemplate *t;
  action=R3Pick("Accounts\n",NULL,"Rename or recolor\nAdd\nDelete unused account\n");
  if (action<0) return;
  if (action!=1 && !(old=BgtPopUpAcct("Choose account\n"))) return;
  if (action==2) {
    for (e=b_head.next;e!=&b_head;e=e->next)
      if (!StrCmp(e->credit,old) || !StrCmp(e->debit,old)) {
	PopUpOk("An entry uses this account.");
	return;
      }
    for (t=t_head.next;t!=&t_head;t=t->next)
      if (!StrCmp(t->b.credit,old) || !StrCmp(t->b.debit,old)) {
	PopUpOk("A template uses this account.");
	return;
      }
  } else {
    name=PopUpGetStr("Name (empty keeps the current name)");
    if (!*name) {
      Free(name);
      if (!old) return;
      name=StrNew(old);
    }
    color=R3Pick("Account color\n",NULL,"Black\nBlue\nGreen\nCyan\nRed\nPurple\nBrown\nLight gray\n"
	"Dark gray\nLight blue\nLight green\nLight cyan\nLight red\nLight purple\nYellow\nWhite\n");
    if (color<0) {
      Free(name);
      return;
    }
    if (old) {
      if (!StrCmp(old,view_acct)) StrCpy(view_acct,name);
      for (e=b_head.next;e!=&b_head;e=e->next)
	if (!e->template) BgtRename(e,old,name);
      for (t=t_head.next;t!=&t_head;t=t->next) {
	BgtTemplatePurge(t);
	BgtRename(&t->b,old,name);
	BgtTemplateExpand(t);
      }
    }
  }
  table=accts_table;
  accts_table=HashTableNew(512);
  accts_table_strs=0;
  for (i=0;i<=table->mask;i++)
    for (h=table->body[i];h;h=h->next)
      if (h->str!=old) StrFileAdd(h->str,&accts_table_strs,accts_table,h->user_data1);
  if (name) StrFileAdd(name,&accts_table_strs,accts_table,color);
  BgtAcctsUpdate;
  StrFileDel(table);
  Free(name);
}

CBgtEntry *BgtPage(I64 pos,I64 rows)
{
  CBgtEntry *e=b_head.next,*selected=NULL;
  I64 i=0,top=pos/rows*rows;
  F64 balance=0;
  DocClear;
  "$$WW,0$$Budget   %s   n new   Enter edit   c copy   p repeat   t template   Ctrl-Y delete\n"
  "a accounts   v view   Esc save   Shift-Esc discard\n",view_acct;
  "   Date       From     To       Balance    Amount   Description\n";
  while (e!=&b_head && i<top+rows) {
    if (!StrCmp(view_acct,e->credit)) balance-=e->amount;
    if (!StrCmp(view_acct,e->debit)) balance+=e->amount;
    if (i>=top) {
      if (i==pos) {
	selected=e;
	"> ";
      } else "  ";
      "$$FG,%d$$%D %8ts %8ts %10.2f %9.2f %s$$FG$$\n",
	BgtAcctColor(e->credit),e->date,e->credit,e->debit,balance,e->amount,e->desc;
    }
    i++;
    e=e->next;
  }
  return selected;
}

U0 Budget()
{
  CBgtEntry *e,*new_entry,*it;
  CBgtTemplate *t,*old;
  I64 pos=0,ch,sc,count,rows,msg;
  U8 *st;
  if (!BgtOpen || !BgtAcctsRead || !BgtDataRead) {
    PopUpOk("Budget closed without saving. Check access and the account, string and data files.");
    return;
  }
  CBgtTemplatesExpand;
  WinMax;
  WinBorder(ON);
  MenuPush(
	"File {"
	"  Abort(,CH_SHIFT_ESC);"
	"  Exit(,CH_ESC);"
	"}"
	"Edit {"
	"  NewEntry(,'n');"
	"  CopyEntry(,'c');"
	"  PeriodicEntry(,'p');"
	"  EditEntry(,'\n');"
	"  DeleteEntry(,CH_CTRLY);"
	"  NewTemplate(,'t');"
	"  AcctsFile(,'a');"
	"}"
	"View {"
	"  ViewAcct(,'v');"
	"}"
	);
  StrCpy(view_acct,"BANK");
  while (TRUE) {
    count=0;
    for (it=b_head.next;it!=&b_head;it=it->next) count++;
    pos=ClampI64(pos,0,MaxI64(count-1,0));
    rows=MaxI64(1,Fs->pix_height/FONT_HEIGHT-6);
    e=BgtPage(pos,rows);
    msg=GetMsg(&ch,&sc,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN);
    if (msg==MSG_MS_L_DOWN) {
      if (3<=sc/FONT_HEIGHT<rows+3) pos=pos/rows*rows+sc/FONT_HEIGHT-3;
      continue;
    }
    if (ch==CH_SHIFT_ESC) break;
    if (ch==CH_ESC) {
      if (BgtSave) break;
      PopUpOk("Could not save. Check free space and try again.");
      continue;
    }
    switch (sc.u8[0]) {
      case SC_CURSOR_UP: pos--; continue;
      case SC_CURSOR_DOWN: pos++; continue;
      case SC_PAGE_UP: pos-=rows; continue;
      case SC_PAGE_DOWN: pos+=rows; continue;
      case SC_HOME: pos=0; continue;
      case SC_END: pos=count-1; continue;
    }
    old=NULL;
    if (e) old=e->template;
    new_entry=NULL;
    switch (ch) {
      case 'a': BgtAccounts; break;
      case 'v':
	if (st=BgtPopUpAcct("View account\n",view_acct)) StrCpy(view_acct,st);
	break;
      case CH_CTRLY:
	if (old) {
	  QueRem(old);
	  BgtTemplateDel(old);
	} else if (e) {
	  QueRem(e);
	  BgtEntryDel(e);
	}
	break;
      case 'p':
	if (e && (t=BgtTemplatePmt(,e))) {
	  BgtTemplateExpand(t,TRUE);
	  BgtTemplateDel(t);
	}
	break;
      case 't':
	if (t=BgtTemplatePmt) {
	  QueIns(t,t_head.last);
	  BgtTemplateExpand(t);
	}
	break;
      case '\n':
	if (old) {
	  if (t=BgtTemplatePmt(old)) {
	    QueRem(old);
	    BgtTemplateDel(old);
	    QueIns(t,t_head.last);
	    BgtTemplateExpand(t);
	  }
	} else if (e && (new_entry=BgtEntryPmt(e))) {
	  QueRem(e);
	  BgtEntryDel(e);
	}
	break;
      case 'c': new_entry=BgtEntryPmt(e); break;
      case 'n': new_entry=BgtEntryPmt; break;
    }
    if (new_entry) {
      BgtIns(new_entry);
      pos=0;
      for (it=b_head.next;it!=new_entry;it=it->next) pos++;
    }
  }
  BgtDel;
  MenuPop;
}
