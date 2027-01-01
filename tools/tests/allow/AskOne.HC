//One question
U8 *st;
I64 size;
FileWrite("names.TXT","began",5);
if (st=FileRead("~/Music/top.TXT",&size)) FileWrite("read.TXT",st,size);
FileWrite("after.TXT","went on",7);
;
