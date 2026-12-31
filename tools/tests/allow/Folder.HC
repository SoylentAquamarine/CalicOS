//Reads a folder of the person's, and tries to do more
#needs read "~/Music" "to list your songs"
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n);
  FileWrite(name,st,StrLen(st));
}
U0 Look()
{
  U8 *st;
  I64 size;
  if (st=FileRead("~/Music/a song (1).TXT",&size)) FileWrite("read.TXT",st,size);
  if (st=FileRead("C:/Home/Music/sub/b.TXT",&size)) FileWrite("sub.TXT",st,size);
  st=FileNames("~/Music");
  FileWrite("names.TXT",st,StrLen(st));
  Keep("write.TXT",FileWrite("~/Music/new.TXT","x",1));
  Keep("over.TXT",FileWrite("~/Music/sub/b.TXT","x",1));
  Keep("del.TXT",Del("~/Music/sub/b.TXT"));
  Keep("beside.TXT",FileRead("~/Musical/c.TXT")!=NULL);
  Keep("out.TXT",FileRead("~/Music/../Once.HC")!=NULL);
  Keep("up.TXT",FileRead("~/Music/sub/top.TXT")!=NULL);	//It is one folder up: FileRead would look there
}
Look;
;
