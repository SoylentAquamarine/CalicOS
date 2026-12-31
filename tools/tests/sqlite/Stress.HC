//Stress.HC - step 16 (damage.py): the commands of First.HC's scripts that stop the machine, make
//the file layer or the allocator fail, and put a damaged file in the database's place.
//The original's side of each is in first.py (class Original), and both must say the same.
//
//  K n torn power    the machine stops at the n-th change to the disk from here (torn: in the
//                    middle of that write; power 1: what the layer held back is lost, Power.HC)
//  V                 the machine is on again: close what was open, open again
//  J kind n rc s     the n-th call of one kind (r w t s z l u k o d a) returns rc; s=1: and
//                    every one after it. n=-1: no fault
//  M n s             the n-th allocation from here fails (s=1: and all after it). n=-1: none
//  G name            close, delete the database, put a copy of the file name in its place, open
//  A                 say how many allocations are held

Csqlite3_mem_methods fi_real,fi_wrap;
I64 fi_oom=-1,fi_oom_sticky=0,fi_oom_base=0;

Bool FiFail()
{//One more allocation. TRUE if it is to fail.
  if (fi_oom<0)
    return FALSE;
  if (fi_oom) {
    fi_oom--;
    return FALSE;
  }
  if (!fi_oom_sticky)
    fi_oom=-1;
  return TRUE;
}

U8 *FiMalloc(I32 n)
{
  if (FiFail)
    return NULL;
  return fi_real.xMalloc(n);
}

U8 *FiRealloc(U8 *p,I32 n)
{
  if (FiFail)
    return NULL;
  return fi_real.xRealloc(p,n);
}

U0 FiMemHook()
{//Before sqlite3_initialize: the allocator the configuration uses, with a chance to say no.
  sqlite3_config(5,&fi_real);	//SQLITE_CONFIG_GETMALLOC
  MemCpy(&fi_wrap,&fi_real,sizeof(Csqlite3_mem_methods));
  fi_wrap.xMalloc=&FiMalloc;
  fi_wrap.xRealloc=&FiRealloc;
  sqlite3_config(4,&fi_wrap);	//SQLITE_CONFIG_MALLOC
}

U0 FiExtra(U8 *cmd)
{
  U8 word[2200],*name,*data,*journal;
  I64 size;
  I32 cur=0,high=0;
  switch (cmd[0]) {
    case 'K':
      sh_left=TNum;
      sh_torn=TNum;
      sh_power=NULL;
      if (TNum)
	sh_power=&PwCut;
      break;
    case 'V':
      FiClose;
      sqlite3_status(9,&cur,&high,0);
      TOut("cut %d\nheld %d\n",sh_dead,cur);	//with everything closed
      sh_dead=sh_torn=FALSE;
      if (sh_power)
	TOut("# lost %d\n",sq_t_lost);
      sh_power=NULL;
      sh_left=-1;
      FiOpen;
      break;
    case 'J':
      TWord(word);
      sh_fkind=word[0];
      sh_fn=TNum;
      sh_frc=TNum;
      sh_fsticky=TNum;
      break;
    case 'M':
      fi_oom=TNum;
      fi_oom_sticky=TNum;
      break;
    case 'G':
      TWord(word);
      name=StrNew(word);
      FiClose;
      Del(FI_DB,FALSE,FALSE,FALSE);
      journal=MStrPrint("%s-journal",FI_DB);
      Del(journal,FALSE,FALSE,FALSE);
      Free(journal);
      size=0;
      data=FileRead(name,&size);
      FileWrite(FI_DB,data,size);
      Free(data);
      Free(name);
      FiOpen;
      break;
    case 'A':
      sqlite3_status(9,&cur,&high,0);
      TOut("held %d\n",cur);
      break;
  }
}
