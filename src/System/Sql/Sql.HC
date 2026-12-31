//Sql.HC - the names Sql() and SqlLoad(), there from start-up. Written by hand.
//
//The database itself is NOT loaded at start-up. This file is all that is: it costs a few
//hundred bytes and no time. The first SqlLoad or Sql() does the rest:
//
//  1. If ::/System/Sqlite/Sqlite.BIN.Z is missing or does not fit the sources or the running
//     kernel, it is compiled with Cmp() (a few seconds, once). Sqlite.STAMP remembers what it
//     was made from.
//  2. The Adam task loads it (SqlApi.HH declares the functions, SqlShell.HC is the shell).
//     So there is one copy for all tasks, with one list of file locks, and it stays when the
//     window that asked for it closes. Two copies would not see each other's locks.
//
//On a boot disk that can't be written the sources are compiled in the Adam task's memory
//instead, every start anew.
//
//What can go wrong: after changing the sources, a copy already loaded stays until a restart.
//Don't #include ::/System/Sqlite/MakeSqlite next to this: it loads a second copy.

#help_index "Database/SQLite"

public Bool sql_loaded=FALSE;
Bool sql_lib_loaded=FALSE;	//the sqlite3_ functions are there: never load a second copy
I64 (*sql_run)(U8 *name,U8 *statements)=NULL; //set by SqlShell.HC
CTask *sql_loader=NULL;		//the task that is loading
I64 sql_loader_num=0,sql_load_guard=0;

I64 SqlStamp()
{//A number that changes when the sources or the kernel do.
  I64 h=sys_compile_time,i;
  CDirEntry *all=FilesFind("::/System/Sqlite/*"),*de=all;
  while (de) {
    if (!(de->attr&RS_ATTR_DIR) && !StrMatch(".BIN",de->name) && !StrMatch(".STAMP",de->name)) {
      for (i=0;de->name[i];i++)
	h=h*31+de->name[i];
      h=h*31+de->size;
      h=h*31+de->datetime;
    }
    de=de->next;
  }
  DirTreeDel(all);
  return h;
}

Bool SqlCompile()
{//Make Sqlite.BIN.Z if the one there does not fit. TRUE if there is a good one afterwards.
  I64 stamp=SqlStamp,size=0,errors=1;
  I64 *old=NULL;
  U8 *dir;
  if (FileFind("::/System/Sqlite/Sqlite.BIN.Z") && FileFind("::/System/Sqlite/Sqlite.STAMP"))
    old=FileRead("::/System/Sqlite/Sqlite.STAMP",&size);
  if (old && size==8 && *old==stamp) {
    Free(old);
    return TRUE;
  }
  Free(old);
  "Preparing the database. This happens once and takes some seconds.\n";
  errors=0;
  FileWrite("::/System/Sqlite/Sqlite.STAMP",&errors,8); //not good until Cmp is through
  dir=DirCur;
  Cd("::/System/Sqlite");
  errors=Cmp("Sqlite",,"Sqlite");
  Cd(dir);
  Free(dir);
  if (errors)
    return FALSE;
  FileWrite("::/System/Sqlite/Sqlite.STAMP",&stamp,8);
  return TRUE;
}

U0 SqlLoadNow()
{
  if (!sql_lib_loaded) {
    if (DrvIsWritable(':')) {
      if (!SqlCompile)
	return;
      Adam("Load(\"::/System/Sqlite/Sqlite\",LDF_SILENT);");
      Adam("#include \"::/System/Sql/SqlApi.HH\";");
    } else {
      "The system disk can't be written: compiling the database in memory.\n";
      Adam("{U8 *d=DirCur; ExeFile(\"::/System/Sqlite/Files\"); Cd(d); Free(d);}");
    }
    if (!HashFind("sqlite3_open",adam_task->hash_table,HTG_ALL))
      return;
    Adam("SqInitTables;");	//the variables whose starting values are set by code
    sql_lib_loaded=TRUE;
  }
  Adam("#include \"::/System/Sql/SqlShell\";");
  sql_loaded=sql_run!=NULL;
}

public Bool SqlLoad(Bool init=TRUE)
{//Load SQLite if it isn't, so that the sqlite3_ functions can be called. Put it on a line of
//its own, before the lines that use them. It also does sqlite3_initialize, which this build
//needs before anything else; init=FALSE leaves that to you, for sqlite3_config().
  Bool in=FALSE;
  while (!sql_loaded && !in) {	//one task loads, the others wait
    while (LBts(&sql_load_guard,0))
      Yield;
    if (!sql_loader || !TaskValidate(sql_loader) || sql_loader->task_num!=sql_loader_num) {
      sql_loader=Fs;
      sql_loader_num=Fs->task_num;
      in=TRUE;
    }
    LBtr(&sql_load_guard,0);
    if (!in)
      Sleep(50);
  }
  if (in) {
    try {
      if (!sql_loaded)
	SqlLoadNow;
    } catch {
      sql_loader=NULL;		//and the exception goes on
    }
    sql_loader=NULL;
  }
  if (!sql_loaded) {
    "SQLite could not be loaded. The Adam task's window may say why.\n";
    return FALSE;
  }
  if (init)
    Adam("sqlite3_initialize;"); //in Adam: what it allocates must not die with this task
  return TRUE;
}

public I64 Sql(U8 *name=NULL,U8 *statements=NULL)
{//The SQL shell on a database file (NULL: a database in memory). With statements, run that
//text and close, asking nothing. Returns 0, or the result code of the first error.
  if (!SqlLoad)
    return 1;
  return (*sql_run)(name,statements);
}

#help_index ""
