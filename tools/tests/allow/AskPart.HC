//A program that a person put into C:/Programs. It takes in a source from a folder that others could write to. Then
//nothing is allowed
#needs parts "~/AskPart" "parts you wrote"
FileWrite("names.TXT","began",5);
if (PartLoad("~/AskPart/Strange")) FileWrite("got.TXT","loaded",6);
if (FileRead("~/Music/top.TXT")) FileWrite("read.TXT","bad",3);
FileWrite("after.TXT","went on",7);
;
