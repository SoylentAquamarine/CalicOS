//One question too, for another folder
U8 *st;
I64 size;
if (st=FileRead("~/Musical/c.TXT",&size)) FileWrite("read.TXT",st,size);
FileWrite("after.TXT","went on",7);
;
