U0 BgtEntryDel2(CBgtEntry *tmpb)
{
  if (tmpb->type!=BE_TEMPLATE_COPY) {
    Free(tmpb->credit);
    Free(tmpb->debit);
    Free(tmpb->desc);
  }
}

CBgtEntry *BgtEntryCopy(CBgtEntry *tmpb,Bool periodic_copy)
{
  CBgtEntry *res=MAlloc(sizeof(CBgtEntry));
  MemCpy(res,tmpb,sizeof(CBgtEntry));
  if (periodic_copy) {
    res->credit=StrNew(tmpb->credit);
    res->debit =StrNew(tmpb->debit);
    res->desc  =StrNew(tmpb->desc);
  }
  return res;
}

U0 BgtEntryDel(CBgtEntry *tmpb)
{
  BgtEntryDel2(tmpb);
  Free(tmpb);
}

U0 BgtIns(CBgtEntry *tmpb)
{
  CBgtEntry	*tmpb1=b_head.next;
  while (tmpb1!=&b_head && tmpb1->date<tmpb->date)
    tmpb1=tmpb1->next;
  QueIns(tmpb,tmpb1->last);
}

Bool BgtField(U8 *label,U8 *value,I64 limit=512)
{
  U8 *s;
  while (TRUE) {
    "%s [%s]: ",label,value;
    s=GetStr;
    if (!StrCmp(s,"!")) {
      Free(s);
      return FALSE;
    }
    if (StrLen(s)<limit) break;
    Free(s);
  }
  if (!StrCmp(s,"-")) *value=0;
  else if (*s=='=' && s[1]) StrCpy(value,s+1);
  else if (*s) StrCpy(value,s);
  Free(s);
  return TRUE;
}

CBgtEntry *BgtEntryPmt(CBgtEntry *dft=NULL)
{
  U8 date[512],credit[512],debit[512],desc[512],*s;
  F64 amount=0;
  CBgtEntry *e;
  StrCpy(date,"*");
  *credit=*debit=*desc=0;
  if (dft) {
    StrPrint(date,"%D",dft->date);
    amount=dft->amount;
    StrCpy(credit,dft->credit);
    StrCpy(debit,dft->debit);
    StrCpy(desc,dft->desc);
  }
  DocClear;
  "Enter keeps a value, - clears it, ! cancels. Empty accounts open the list.\n";
  if (!BgtField("Date",date)) return NULL;
  amount=GetF64("Amount [%.2f]: ",amount);
  if (!BgtField("Credit from",credit)) return NULL;
  if (!*credit) {
    if (!(s=BgtPopUpAcct("Credit from\n"))) return NULL;
    StrCpy(credit,s);
  }
  if (!BgtField("Debit to",debit)) return NULL;
  if (!*debit) {
    if (!(s=BgtPopUpAcct("Debit to\n"))) return NULL;
    StrCpy(debit,s);
  }
  if (!BgtField("Description",desc)) return NULL;
  e=CAlloc(sizeof(CBgtEntry));
  e->date=Str2Date(date);
  e->amount=amount;
  e->credit=StrNew(credit);
  e->debit=StrNew(debit);
  e->desc=StrNew(desc);
  StrFileAdd(credit,&accts_table_strs,accts_table);
  StrFileAdd(debit,&accts_table_strs,accts_table);
  return e;
}
