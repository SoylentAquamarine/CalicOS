//A person's own program can't take in sources from elsewhere. If it ever could, nothing would be allowed after it:
//allow_vm.py marks it in the kernel as if it had, while it sleeps
#needs parts "~/Home-Ask-AskPart.HC" "parts of its own"
if (PartLoad("~/Home-Ask-AskPart.HC/Strange")) FileWrite("got.TXT","loaded",6);
FileWrite("names.TXT","began",5);
Sleep(2500);
if (FileRead("~/Music/top.TXT")) FileWrite("read.TXT","bad",3);
FileWrite("after.TXT","went on",7);
;
