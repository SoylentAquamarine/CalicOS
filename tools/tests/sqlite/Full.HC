//Full.HC - step 16 (full.py): what needs no yardstick. A small disk E: that fills up, memory that
//runs out for real, 100 opens and closes, speed, and commits until the VM is killed. full.py
//puts one line "#define FU_PART_..." in front to choose.

I64 sq_opc[256];
#include "C:/Temp/Sq/Files"
SqInitTables;
sqlite3_config(9,1);		//count allocations
#include "C:/Temp/TLib"

I64 fu_bad=0,fu_checks=0,fu_hash=0;
U8 fu_first[256];

U0 FuCheck(Bool ok,U8 *what)
{
  fu_checks++;
  if (!ok) {
    fu_bad++;
    TOut("FAIL %s\n",what);
    SqSerial("FAIL %s\n",what);
  }
}

I32 FuRow(U8 *arg,I32 n,U8 **v,U8 **names)
{//Every value of every row into one hash; the first one kept as text.
  I64 i,j;
  no_warn arg,names;
  for (i=0;i<n;i++) {
    if (v[i]) {
      if (!fu_first[0])
	StrCpy(fu_first,v[i]);		//short ones only are asked for this way
      for (j=0;v[i][j];j++)
	fu_hash=(fu_hash^v[i][j])*0x100000001B3;
    }
    fu_hash=(fu_hash^31)*0x100000001B3;
  }
  return 0;
}

I64 FuExec(Csqlite3 *db,U8 *sql)
{
  U8 *err=NULL;
  I64 rc;
  fu_hash=0xCBF29CE484222325;
  fu_first[0]=0;
  rc=sqlite3_exec(db,sql,&FuRow,NULL,&err);
  sqlite3_free(err);
  return rc;
}

I64 FuNum(Csqlite3 *db,U8 *sql)
{//The one number sql answers, or -1.
  if (FuExec(db,sql) || !fu_first[0])
    return -1;
  return Str2I64(fu_first);
}

Bool FuSound(Csqlite3 *db,U8 *schema="main")
{
  U8 *s=MStrPrint("PRAGMA %s.integrity_check",schema);
  I64 rc=FuExec(db,s);
  Free(s);
  if (rc || StrCmp(fu_first,"ok"))
    TOut("integrity_check: %d %s\n",rc,fu_first);
  return !rc && !StrCmp(fu_first,"ok");
}

I64 FuState(Csqlite3 *db)
{//A hash of table t.
  if (FuExec(db,"SELECT a, b, c FROM t ORDER BY a"))
    return 0;
  return fu_hash;
}
