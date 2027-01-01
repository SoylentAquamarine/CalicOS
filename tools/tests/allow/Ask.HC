//A person's own program, in C:/Home/Ask. It doesn't say what it needs: each folder is asked for when it looks there
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n);
  FileWrite(name,st,StrLen(st));
}
U0 Look()
{
  U8 *st;
  I64 size;
  if (st=FileRead("Beside.TXT",&size)) FileWrite("read.TXT",st,size);	//The first question
  Keep("same.TXT",FileFind("C:/Home/Ask/Two.TXT")+FileFind("~/Ask/Two.TXT")+FileFind("../Ask/Two.TXT"));
  if (st=FileRead("In/deep.TXT",&size)) FileWrite("sub.TXT",st,size);	//The second: a folder inside it
  st=FileNames("~/Music");	//The third
  FileWrite("names.TXT",st,StrLen(st));
  Keep("up.TXT",FileFind("~/Musical/c.TXT"));	//After three times no: not asked. After three times yes: the fourth
  Keep("write.TXT",FileWrite("C:/Home/Ask/Beside.TXT","mine",4));	//Into its own folder
  if (st=FileRead("C:/Home/Ask/Beside.TXT",&size)) FileWrite("over.TXT",st,size);
  Keep("del.TXT",Del("C:/Home/Ask/Two.TXT"));
  Keep("out.TXT",FileFind("Nothing.TXT"));
  Del("C:/Home/Ask/Beside.TXT");
}
Look;
;
