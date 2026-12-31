U0 BgtAcctsUpdate()
{
  CBgtEntry	*tmpb;
  CBgtTemplate	*tmpt;
  tmpb=b_head.next;
  while (tmpb!=&b_head) {
    if (tmpb->type!=BE_TEMPLATE_COPY) {
      tmpb->credit_idx=StrFileAdd(tmpb->credit,
	    &accts_table_strs,accts_table);
      tmpb->debit_idx =StrFileAdd(tmpb->debit,
	    &accts_table_strs,accts_table);
    }
    tmpb=tmpb->next;
  }
  tmpt=t_head.next;
  while (tmpt!=&t_head) {
    tmpt->b.credit_idx=StrFileAdd(tmpt->b.credit,
	  &accts_table_strs,accts_table);
    tmpt->b.debit_idx =StrFileAdd(tmpt->b.debit,
	  &accts_table_strs,accts_table);
    tmpt=tmpt->next;
  }
}

Bool BgtAcctsWrite()
{
  BgtAcctsUpdate;
  return StrFileWrite(bgt_accts_file,accts_table,TRUE);
}

Bool BgtAcctsRead()
{
  I64	i,max_num;
  U8	*colors,**s=StrFileRead(bgt_accts_file,&max_num,&colors,TRUE);
  if (!s) return FALSE;
  StrFileDel(accts_table);
  accts_table=HashTableNew(512);
  accts_table_strs=0;
  for (i=0;i<=max_num;i++)
    if (s[i])
      StrFileAdd(s[i],&accts_table_strs,accts_table,colors[i]);
  StrFileArrDel(s,max_num);
  Free(colors);
  return TRUE;
}

I64 BgtAcctColor(U8 *st)
{
  CHashGeneric *tmph;
  if (tmph=HashFind(st,accts_table,SFT_GENERIC))
    return tmph->user_data1;
  else
    return BLACK;
}

U8 *BgtPopUpAcct(U8 *header,U8 *dft=NULL)
{
  I64 i,j=0,k,n=0;
  CHashGeneric *h,**a;
  U8 *lines=CAlloc(30000),*dst,*res=NULL;
  a=CAlloc(accts_table_strs*sizeof(CHashGeneric *));
  for (i=0;i<=accts_table->mask;i++)
    for (h=accts_table->body[i];h;h=h->next) {
      a[n++]=h;
      if (dft && !StrCmp(dft,h->str)) j=(n-1)/50*50;
    }
  while (n) {
    dst=lines;
    for (k=j;k<n && k<j+50;k++) {
      StrPrint(dst,"%s  (%Z)\n",a[k]->str,a[k]->user_data1,"ST_COLORS");
      dst+=StrLen(dst);
    }
    if (n>50) StrCpy(dst,"Next page\n");
    i=R3Pick(header,NULL,lines);
    if (i<0) break;
    if (i+j<k) {
      res=a[i+j]->str;
      break;
    }
    j=k;
    if (j==n) j=0;
  }
  Free(lines);
  Free(a);
  return res;
}
