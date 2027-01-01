//Never stops compiling: the test ends its task in the middle of it
#needs parts "Own" "to test them"
I64 ran=0;
while (TRUE) PartLoad("Own/Bad2");
;
