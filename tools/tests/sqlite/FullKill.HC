//FullKill.HC - step 16 (full.py kill): transaction after transaction until the VM is killed.
//C:/Temp/K.db was made on the PC; C:/Temp/Mode.SQL says how to commit.
#include "C:/Temp/Full"

U0 FkMain()
{
  Csqlite3 *db=NULL;
  I64 i,from,to;
  U8 *s;
  sqlite3_initialize;
  sqlite3_open("C:/Temp/K.db",&db);
  s=FileRead("C:/Temp/Mode.SQL");
  if (FuExec(db,s))
    SqSerial("FAIL mode\n");
  Free(s);
  for (i=1;i<1000000;i++) {
    from=1+(i*7)%200;
    to=1+(i*13+5)%200;
    s=MStrPrint("BEGIN; UPDATE acct SET bal=bal-%d WHERE id=%d; UPDATE acct SET bal=bal+%d "
	"WHERE id=%d; INSERT INTO log VALUES(%d,%d,%d,%d,zeroblob(%d)); COMMIT",i%50,from,i%50,to,
	i,from,to,i%50,(i*97)%1500);
    if (FuExec(db,s)) {
      SqSerial("FAIL commit %d\n",i);
      return;
    }
    Free(s);
    SqSerial("SQ-C %d\n",i);
    if (i==1)
      SqSerial("SQ-GO\n");
  }
}

FkMain;
