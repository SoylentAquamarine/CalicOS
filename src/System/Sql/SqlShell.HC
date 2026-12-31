//SqlShell.HC - the shell behind Sql(), and SqlSafe(). Written by hand. Compiled in the Adam
//task by SqlLoad, after SQLite; it runs in whatever task calls Sql().
//
//Everything that comes out of a database is printed through SqlSafe: CalicOS reads commands
//between dollar signs in printed text, so a value, a table's name or an error's text could
//otherwise make a button that runs code.
//
//The database is closed, and an open transaction rolled back, when the shell is left by
//.quit, at the end of given statements, by an exception, by Shift-Esc or when its window is
//closed. A task killed inside a call of SQLite is left alone (the connection is half way
//through something): the journal on disk then undoes the transaction at the next opening, and
//the file layer gives the dead task's locks back.

#help_index "Database/SQLite"

#define SQL_SHOW_MAX	1000	//bytes of one value that are shown
#define SQL_WIDTH_MAX	40	//widest a column is padded to
#define SQL_HOLD	100	//rows looked at before the widths are fixed
#define SQL_HOLD_MS	500	//and the longest they are held back
#define SQL_COLS_MAX	64	//columns that get padding

U8 *sql_hex="0123456789ABCDEF";

public U8 *SqlSafe(U8 *s,I64 len=-1,Bool lines=FALSE)
{//A copy of s that prints as it is: dollar signs doubled, control characters written as
//\n, \t or \xNN. lines=TRUE keeps new lines, for text of several lines. Free it.
  U8 *res,*d;
  I64 i,c;
  if (!s)
    return StrNew("");
  if (len<0)
    len=StrLen(s);
  d=res=MAlloc(len*4+1);
  for (i=0;i<len;i++) {
    c=s[i];
    if (c=='$$') {
      *d++=c;
      *d++=c;
    } else if (c=='\n' && lines)
      *d++=c;
    else if (c=='\t' && lines)
      *d++=' ';
    else if (c=='\r' && lines) {
    } else if (c<32 || c==127) {
      *d++='\\';
      if (c=='\n')
	*d++='n';
      else if (c=='\t')
	*d++='t';
      else if (c=='\r')
	*d++='r';
      else {
	*d++='x';
	*d++=sql_hex[c>>4];
	*d++=sql_hex[c&15];
      }
    } else
      *d++=c;
  }
  *d=0;
  return res;
}

U0 SqlPrint(U8 *s,I64 len=-1,Bool lines=FALSE)
{
  U8 *safe=SqlSafe(s,len,lines);
  "%s",safe;
  Free(safe);
}

class CSqlShell
{//One Sql() at work. In the memory of the task that runs it.
  CSqlShell *next;		//all of them, for the end of a task
  CTask *task;
  Csqlite3 *db;
  Csqlite3_stmt *stmt;		//the statement being run
  I64 busy;			//inside a call of SQLite
  U0 (*old_end_cb)();
  U8 *buf;			//lines of a statement that isn't finished
  I64 len,cap;
  I64 err;			//first result code that was not OK
  Bool script,quit,quoted;	//quoted: buf ends inside quotes or a comment
  Bool was_in;			//a transaction was open before this statement
};

CSqlShell *sql_shells=NULL;

//---- calls of SQLite. Ctrl-Alt-C never leaves the database half way through something: a
//statement ends as interrupted, and the break is thrown when the call is over (Runtime.HC).

extern Bool SqApiTurn();	//Api.HC: not a function of SQLite, so not in SqlApi.HH

U0 SqlWait()
{//Only one task at a time is inside SQLite. Wait for another one here, where Ctrl-Alt-C can
 //end the wait: nothing yields between this and the call that follows.
  I64 t=cnts.jiffies;
  Bool told=FALSE;
  while (SqApiTurn) {
    if (!told && cnts.jiffies>t+JIFFY_FREQ) {
      "Another task's statement is running; waiting. Ctrl-Alt-C gives up.\n";
      told=TRUE;
    }
  }
}

U0 SqlIn(CSqlShell *sh)
{
  BreakLock;
  sh->busy++;
}

U0 SqlOut(CSqlShell *sh)
{
  sh->busy--;
  if (!sh->busy)
    BreakUnlock;		//a Ctrl-Alt-C that waited is thrown here
}

U0 SqlUnlink(CSqlShell *sh)
{
  CSqlShell **p=&sql_shells;
  while (*p && *p!=sh)
    p=&(*p)->next;
  if (*p)
    *p=sh->next;
}

U0 SqlClose(CSqlShell *sh,Bool say)
{//Roll back and close. Also finishes a statement that an exception left.
  if (!sh->db)
    return;
  BreakLock;
  sh->busy++;			//if the task is killed now, leave the connection alone
  if (sh->stmt) {
    sqlite3_finalize(sh->stmt);
    sh->stmt=NULL;
  }
  //A Ctrl-Alt-C still waiting would interrupt the ROLLBACK, and we are closing anyway.
  LBtr(&Fs->task_flags,TASKf_PENDING_BREAK);
  if (!sqlite3_get_autocommit(sh->db)) {
    if (sqlite3_exec(sh->db,"ROLLBACK",NULL,NULL,NULL))
      "The open transaction could not be rolled back here; the next opening does it.\n";
    else if (say)
      "The open transaction was rolled back: nothing since BEGIN was saved.\n";
  }
  sqlite3_close_v2(sh->db);
  sh->db=NULL;
  sh->busy--;
  BreakUnlock;
}

U0 SqlTaskEnd()
{//The task is being ended (its window was closed, or Shift-Esc) with a database open.
  CSqlShell *sh=sql_shells;
  U0 (*cb)();
  cb=NULL;
  while (sh) {
    if (sh->task==Fs) {
      if (!sh->busy)
	SqlClose(sh,FALSE);
      cb=sh->old_end_cb;	//the last one found is the outermost
      SqlUnlink(sh);
      sh=sql_shells;
    } else
      sh=sh->next;
  }
  Fs->task_end_cb=cb;
  Exit;
}

//---- what goes wrong, in plain words

U0 SqlError(CSqlShell *sh,I64 rc,Bool was_in)
{
  if (!sh->err)
    sh->err=rc;
  "Error: ";
  if (sh->db)
    SqlPrint(sqlite3_errmsg(sh->db),,TRUE);
  else
    SqlPrint(sqlite3_errstr(rc),,TRUE);
  "\n";
  switch (rc&0xFF) {
    case SQLITE_CANTOPEN:
      "The file can't be opened. Does the folder exist? Names: at most 29 letters, no .Z, no '!'.\n";
      break;
    case SQLITE_FULL:
      "The disk or the database is full. To delete rows on a full disk, see help on Sqlite.\n";
      break;
    case SQLITE_NOMEM:
      "Out of memory. Try fewer rows at once.\n";
      break;
    case SQLITE_READONLY:
      "This database can't be changed. CalicOS writes only on FAT disks.\n";
      break;
    case SQLITE_BUSY:
      "Another window is using the database. Try again when it is done.\n";
      break;
    case SQLITE_NOTADB:
      "This file is not an SQLite database.\n";
      break;
    case SQLITE_CORRUPT:
      "The database is damaged. Do not write to it; copy what can still be read.\n";
      break;
  }
  if (sh->db && was_in) {
    if (sqlite3_get_autocommit(sh->db))
      "The whole transaction was rolled back.\n";
    else if (!sh->script)
      "A transaction is still open: COMMIT; keeps what worked, ROLLBACK; undoes it.\n";
  }
}

//---- rows

I64 SqlWidth(U8 *s)
{//Columns on the screen that a safe string takes: a doubled dollar sign shows as one.
  I64 n=0;
  while (*s) {
    if (*s=='$$' && s[1]=='$$')
      s++;
    s++;
    n++;
  }
  return n;
}

U8 *SqlCell(Csqlite3_stmt *st,I64 i)
{//One value of the row, safe to print.
  I64 type=sqlite3_column_type(st,i),n,j,show;
  U8 *p,*hex,*d,*safe,*res;
  if (type==SQLITE_NULL)
    return StrNew("NULL");
  if (type==SQLITE_BLOB) {
    p=sqlite3_column_blob(st,i);
    n=sqlite3_column_bytes(st,i);
    show=MinI64(n,32);
    d=hex=MAlloc(show*2+1);
    for (j=0;j<show;j++) {
      *d++=sql_hex[p[j]>>4];
      *d++=sql_hex[p[j]&15];
    }
    *d=0;
    if (show<n)
      res=MStrPrint("x'%s...' (%d bytes)",hex,n);
    else
      res=MStrPrint("x'%s'",hex);
    Free(hex);
    return res;
  }
  p=sqlite3_column_text(st,i);
  if (!p)
    return StrNew("?");		//out of memory: the step that follows says so
  n=sqlite3_column_bytes(st,i);
  safe=SqlSafe(p,MinI64(n,SQL_SHOW_MAX));
  if (n<=SQL_SHOW_MAX)
    return safe;
  res=MStrPrint("%s... (%d bytes)",safe,n);
  Free(safe);
  return res;
}

U0 SqlRow(U8 **cell,I64 n,I64 *width)
{//Print one line of a table and free its cells.
  I64 i,pad;
  for (i=0;i<n;i++) {
    if (i)
      " | ";
    "%s",cell[i];
    if (i<n-1 && i<SQL_COLS_MAX)
      for (pad=width[i]-SqlWidth(cell[i]);pad>0;pad--)
	" ";
    Free(cell[i]);
  }
  "\n";
}

U0 SqlHeld(U8 **held,I64 rows,I64 n,I64 *width)
{//The names, a line under them, and the rows kept back to find the widths.
  I64 i,j,pad;
  for (i=0;i<=rows;i++) {
    SqlRow(held+i*n,n,width);
    if (!i) {
      for (j=0;j<n;j++) {
	if (j)
	  "-+-";
	if (j<SQL_COLS_MAX)
	  for (pad=0;pad<width[j];pad++)
	    "-";
      }
      "\n";
    }
  }
}

I64 SqlRows(CSqlShell *sh)
{//Step through sh->stmt and print what it gives. Returns the last step's result.
  Csqlite3_stmt *st=sh->stmt;
  I64 n=sqlite3_column_count(st),rc,rows=0,i,w,changes=sqlite3_total_changes(sh->db);
  I64 width[SQL_COLS_MAX],yielded=cnts.jiffies,started=cnts.jiffies;
  U8 **held=NULL,**cell,*name;
  Bool printed=FALSE;
  if (n) {
    held=CAlloc((SQL_HOLD+1)*n*sizeof(U8 *));
    for (i=0;i<n;i++) {
      name=sqlite3_column_name(st,i);
      held[i]=SqlSafe(name);
      if (i<SQL_COLS_MAX)
	width[i]=MinI64(SqlWidth(held[i]),SQL_WIDTH_MAX);
    }
    cell=CAlloc(n*sizeof(U8 *));
  }
  while (TRUE) {
    SqlWait;
    SqlIn(sh);
    rc=sqlite3_step(st);
    SqlOut(sh);
    if (rc!=SQLITE_ROW)
      break;
    rows++;
    if (cnts.jiffies>yielded+20) {
      Yield;			//the windows stay alive, and Ctrl-Alt-C arrives
      yielded=cnts.jiffies;
    }
    if (!printed) {
      for (i=0;i<n;i++) {
	held[rows*n+i]=SqlCell(st,i);
	if (i<SQL_COLS_MAX) {
	  w=MinI64(SqlWidth(held[rows*n+i]),SQL_WIDTH_MAX);
	  width[i]=MaxI64(width[i],w);
	}
      }
      if (n && (rows==SQL_HOLD || cnts.jiffies>started+SQL_HOLD_MS)) {
	SqlHeld(held,rows,n,width);
	printed=TRUE;
      }
    } else {
      for (i=0;i<n;i++)
	cell[i]=SqlCell(st,i);
      SqlRow(cell,n,width);
    }
  }
  if (n) {
    if (!printed && (rows || rc==SQLITE_DONE))
      SqlHeld(held,rows,n,width);
    else if (!printed)
      for (i=0;i<n;i++)
	Free(held[i]);
    Free(held);
    Free(cell);
    if (rc==SQLITE_DONE) {
      if (rows==1)
	"(1 row)\n";
      else
	"(%d rows)\n",rows;
    }
  } else if (rc==SQLITE_DONE) {
    changes=sqlite3_total_changes(sh->db)-changes;
    if (changes==1)
      "ok, 1 row changed\n";
    else if (changes)
      "ok, %d rows changed\n",changes;
    else
      "ok\n";
  }
  return rc;
}

//---- statements

U8 *SqlBlank(U8 *p)
{//Skip blanks and finished comments.
  U8 *end;
  while (TRUE) {
    if (*p && *p<=' ')
      p++;
    else if (p[0]=='-' && p[1]=='-') {
      while (*p && *p!='\n')
	p++;
    } else if (p[0]=='/' && p[1]=='*') {
      if (!(end=StrMatch("*/",p+2)))
	return p;
      p=end+2;
    } else
      return p;
  }
}

U8 *SqlSemi(U8 *p,Bool *_quoted)
{//Past the first ';' that is not inside quotes or a comment, or NULL.
  I64 c;
  *_quoted=FALSE;
  while (c=*p++) {
    if (c==';')
      return p;
    if (c=='\'' || c=='"' || c=='`' || c=='[') {
      if (c=='[')
	c=']';
      while (*p && *p!=c)
	p++;
      if (!*p)
	goto ss_open;
      p++;
    } else if (c=='-' && *p=='-') {
      while (*p && *p!='\n')
	p++;
    } else if (c=='/' && *p=='*') {
      p++;
      while (*p && !(p[0]=='*' && p[1]=='/'))
	p++;
      if (!*p)
	goto ss_open;
      p+=2;
    }
  }
  return NULL;
ss_open:
  *_quoted=TRUE;
  return NULL;
}

U0 SqlRun(CSqlShell *sh)
{//Run the finished statements in the buffer and keep the rest.
  U8 *p=sh->buf,*end,*tail;
  I64 rc;
  Bool was_in;
  while (TRUE) {
    p=SqlBlank(p);
    if (!(end=SqlSemi(p,&sh->quoted))) {
      if (!*p)
	p="";			//only blanks and comments were left
      break;
    }
    was_in=sh->was_in=!sqlite3_get_autocommit(sh->db);
    tail=NULL;
    SqlWait;
    SqlIn(sh);
    rc=sqlite3_prepare_v2(sh->db,p,-1,&sh->stmt,&tail);
    SqlOut(sh);
    //a ';' inside a statement, as in CREATE TRIGGER ... BEGIN ...; END; the rest is to come
    if (rc && !StrCmp(sqlite3_errmsg(sh->db),"incomplete input"))
      break;
    if (rc) {
      SqlError(sh,rc,was_in);
      if (*SqlBlank(end) && !sh->script)
	"The rest of the line was not run.\n";
      p="";
      sh->quoted=FALSE;
      break;
    }
    if (sh->stmt) {
      rc=SqlRows(sh);
      if (rc!=SQLITE_DONE)
	SqlError(sh,rc,was_in);
      SqlIn(sh);
      sqlite3_finalize(sh->stmt);
      sh->stmt=NULL;
      SqlOut(sh);
      if (rc!=SQLITE_DONE) {
	if (*SqlBlank(tail) && !sh->script)
	  "The rest of the line was not run.\n";
	p="";
	sh->quoted=FALSE;
	break;
      }
    }
    p=tail;
  }
  sh->len=StrLen(p);
  MemCpy(sh->buf,p,sh->len+1);	//moves down, front first
}

//---- commands that start with a full stop

U0 SqlHelp()
{
  "End each statement with ';'. It may go over several lines.\n"
  ".tables          the tables and views\n"
  ".schema [name]   how they were made\n"
  ".cancel          forget a statement that isn't finished\n"
  ".help            this\n"
  ".quit            close (Shift-Esc ends the window too)\n"
  "Changes are saved at once unless you said BEGIN; then COMMIT; saves them.\n"
  "Ctrl-Alt-C stops a statement that takes long.\n";
}

I64 SqlList(CSqlShell *sh,U8 *sql,U8 *arg,U8 *end)
{//Print the one column of a query, a line each with end behind. Returns how many, -1 for an
//error.
  I64 rc,n=0;
  sh->was_in=!sqlite3_get_autocommit(sh->db);
  SqlWait;
  SqlIn(sh);
  rc=sqlite3_prepare_v2(sh->db,sql,-1,&sh->stmt,NULL);
  SqlOut(sh);
  if (!rc) {
    if (arg)
      sqlite3_bind_text(sh->stmt,1,arg,-1,SQLITE_TRANSIENT);
    while (TRUE) {
      SqlWait;
      SqlIn(sh);
      rc=sqlite3_step(sh->stmt);
      SqlOut(sh);
      if (rc!=SQLITE_ROW)
	break;
      SqlPrint(sqlite3_column_text(sh->stmt,0),,TRUE);
      "%s",end;
      n++;
    }
    if (rc==SQLITE_DONE)
      rc=SQLITE_OK;
  }
  if (rc)
    SqlError(sh,rc,FALSE);
  SqlIn(sh);
  sqlite3_finalize(sh->stmt);
  sh->stmt=NULL;
  SqlOut(sh);
  if (rc)
    return -1;
  return n;
}

U0 SqlCommand(CSqlShell *sh,U8 *line)
{
  U8 *word=StrNew(line),*arg=word;
  I64 n;
  while (*arg>' ')
    arg++;
  if (*arg)
    *arg++=0;
  while (*arg && *arg<=' ')
    arg++;
  n=StrLen(arg);
  while (n && (arg[n-1]<=' ' || arg[n-1]==';'))
    arg[--n]=0;
  n=StrLen(word);
  if (n && word[n-1]==';')
    word[n-1]=0;
  if (!StrICmp(word,".quit") || !StrICmp(word,".exit"))
    sh->quit=TRUE;
  else if (!StrICmp(word,".cancel")) {
    sh->len=sh->buf[0]=0;
    sh->quoted=FALSE;
  }
  else if (!StrICmp(word,".help"))
    SqlHelp;
  else if (!StrICmp(word,".tables")) {
    if (!SqlList(sh,"SELECT name FROM sqlite_schema WHERE type IN ('table','view') AND "
	  "name NOT LIKE 'sqlite~_%' ESCAPE '~' UNION ALL SELECT 'temp.'||name FROM "
	  "sqlite_temp_schema WHERE type IN ('table','view') ORDER BY 1",NULL,"\n"))
      "(no tables)\n";
  } else if (!StrICmp(word,".schema")) {
    if (*arg)
      n=SqlList(sh,"SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL AND "
	    "tbl_name=?1 COLLATE NOCASE UNION ALL SELECT sql FROM sqlite_temp_schema WHERE "
	    "sql IS NOT NULL AND tbl_name=?1 COLLATE NOCASE",arg,";\n");
    else
      n=SqlList(sh,"SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL UNION ALL "
	    "SELECT sql FROM sqlite_temp_schema WHERE sql IS NOT NULL",NULL,";\n");
    if (!n)
      "(nothing)\n";
  } else {
    "Unknown command ";
    SqlPrint(word);
    ". Try .help\n";
    if (!sh->err)
      sh->err=SQLITE_ERROR;
  }
  Free(word);
}

U0 SqlLine(CSqlShell *sh,U8 *line)
{//One line, typed or of the given text, without its new line.
  U8 *p=line,*bigger;
  I64 n;
  while (*p==' ' || *p=='\t')
    p++;
  //A full stop starts a command, but not inside a string, and .5 is a number. When typing,
  //.cancel and .quit work there too: the way out of a quote that was never closed.
  if (p[0]=='.' && !('0'<=p[1]<='9') && (!sh->quoted ||
	!sh->script && (!StrICmp(p,".cancel") || !StrICmp(p,".quit")))) {
    SqlCommand(sh,p);
    return;
  }
  n=StrLen(line);
  if (sh->len+n+2>sh->cap) {
    sh->cap=(sh->len+n+2)*2;
    bigger=MAlloc(sh->cap);
    MemCpy(bigger,sh->buf,sh->len);
    Free(sh->buf);
    sh->buf=bigger;
  }
  MemCpy(sh->buf+sh->len,line,n);
  sh->len+=n;
  sh->buf[sh->len++]='\n';
  sh->buf[sh->len]=0;
  SqlRun(sh);
}

U0 SqlScript(CSqlShell *sh,U8 *text)
{//Run given text. It stops at the first error.
  U8 *s=StrNew(text),*p=s,*next;
  while (p && !sh->err && !sh->quit) {
    if (next=StrFirstOcc(p,"\n"))
      *next++=0;
    SqlLine(sh,p);
    p=next;
  }
  if (!sh->err && !sh->quit && sh->len) {
    SqlLine(sh,";");		//the last ';' may be left out
    if (sh->len) {
      "Error: the last statement is not finished.\n";
      sh->err=SQLITE_ERROR;
    }
  }
  Free(s);
}

U0 SqlAsk(CSqlShell *sh)
{//Read lines and run them until .quit.
  U8 *line;
  while (!sh->quit) {
    if (sh->len)
      "  ...> ";
    else if (sqlite3_get_autocommit(sh->db))
      "sql> ";
    else
      "sql (transaction open)> ";
    line=NULL;
    try {
      line=GetStr(,,GSF_SHIFT_ESC_EXIT);
      SqlLine(sh,line);
    } catch {
      if (Fs->except_ch=='Break') {
	Fs->catch_except=TRUE;
	"\nStopped.\n";
	SqlIn(sh);
	sqlite3_finalize(sh->stmt);
	sh->stmt=NULL;
	SqlOut(sh);
	sh->len=sh->buf[0]=0;
	sh->quoted=FALSE;
	if (sh->was_in && sqlite3_get_autocommit(sh->db))
	  "The whole transaction was rolled back.\n";
	sh->was_in=FALSE;
      }
    }
    Free(line);
  }
}

I64 SqlShellRun(U8 *name,U8 *statements)
{
  CSqlShell *sh=CAlloc(sizeof(CSqlShell));
  U8 *full;
  I64 rc;
  Bool is_new=FALSE;
  if (!name || !*name)
    name=":memory:";
  if (*name==':' && name[1]!=':')
    full=StrNew(name);
  else {
    full=FileNameAbs(name);
    is_new=!FileFind(full);
  }
  sh->task=Fs;
  sh->script=statements!=NULL;
  sh->cap=256;
  sh->buf=CAlloc(sh->cap);
  SqlWait;
  rc=sqlite3_open(full,&sh->db);
  if (rc) {
    "Can't open ";
    SqlPrint(full);
    ".\n";
    SqlError(sh,rc,FALSE);
    sqlite3_close_v2(sh->db);
    sh->db=NULL;
  } else {
    sh->old_end_cb=Fs->task_end_cb;
    sh->next=sql_shells;
    sql_shells=sh;
    Fs->task_end_cb=&SqlTaskEnd;
    if (!sh->script) {
      "SQLite %s, ",sqlite3_libversion;
      SqlPrint(full);
      if (is_new)
	" (new)";
      ".\n.help explains; .quit closes.\n";
    }
    try {
      if (sh->script)
	SqlScript(sh,statements);
      else
	SqlAsk(sh);
    } catch {			//the exception goes on after this
      sh->busy=0;
      SqlClose(sh,TRUE);
      SqlUnlink(sh);
      Fs->task_end_cb=sh->old_end_cb;
    }
    SqlClose(sh,TRUE);
    SqlUnlink(sh);
    Fs->task_end_cb=sh->old_end_cb;
  }
  rc=sh->err;
  Free(full);
  Free(sh->buf);
  Free(sh);
  return rc;
}

#help_index ""

sql_run=&SqlShellRun;
