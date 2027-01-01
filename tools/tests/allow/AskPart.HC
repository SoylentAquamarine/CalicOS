//It takes in a source from its own folder in Ring3, which any program could have written there. Then nothing is allowed
#needs parts "~/Home-Ask-AskPart.HC" "parts of its own"
FileWrite("names.TXT","began",5);
if (PartLoad("~/Home-Ask-AskPart.HC/Strange")) FileWrite("got.TXT","loaded",6);
if (FileRead("~/Music/top.TXT")) FileWrite("read.TXT","bad",3);
FileWrite("after.TXT","went on",7);
;
