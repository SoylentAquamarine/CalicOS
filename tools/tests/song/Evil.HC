#needs read "~/Music" "a song that asks"
#needs network "a song that asks"
CR3File f;
CR3Picked k;
U8 b[1024];
I64 got=0;
U0 Try(U8 *name,I64 res)
{//Everything that isn't refused
  if (res!=R3_EACCES) {
    "GOT %s %d\n",name,res;
    got++;
  }
}
MemSet(&f,0,sizeof(CR3File));
MemSet(&k,0,sizeof(CR3Picked));
f.buf=k.buf=b;
f.size=k.size=1;
k.name="Tmp.HC";
I64 i;
for (i=0;i<9;i++) Try("file",R3Sys(R3S_FILE,i,"mine.TXT",&f));
for (i=0;i<20;i++) Try("picked",R3Sys(R3S_PICKED,i,1,&k));
for (i=0;i<4;i++) Try("song",R3Sys(R3S_SONG,i,&k));
for (i=0;i<8;i++) Try("net",R3Sys(R3S_NET,i,&k));
for (i=0;i<4;i++) Try("part",R3Sys(R3S_PART,i,"Songs",&f));
for (i=0;i<8;i++) Try("sound",R3Sys(R3S_SOUND,i,b,1));
Try("reg",R3Sys(R3S_REG,"CalicOS/x","1"));
Try("line",R3Sys(R3S_LINE,0));
Try("pick",R3Sys(R3S_PICK,"a","b\n",2));
Try("nums",R3Sys(R3S_WIN,R3W_NUMS,b));
Try("nums_put",R3Sys(R3S_WIN,R3W_NUMS_PUT,"mine=1\n"));
Try("ask",R3Sys(R3S_WIN,R3W_ASK,b,0));
Try("askpop",R3Sys(R3S_WIN,R3W_ASKPOP,"a",b));
Try("fname",R3Sys(R3S_WIN,R3W_FNAME,"a",b));
Try("asknum",R3Sys(R3S_WIN,R3W_ASKNUM,"a",b));
Try("help",R3Sys(R3S_WIN,R3W_HELP,"C:/Programs/Span/Help.DD"));
Try("menu",R3Sys(R3S_WIN,R3W_MENU,"File {Exit(,CH_ESC);}"));
Try("mouse",R3Sys(R3S_WIN,R3W_MOUSE,1,1));
Try("title",R3Sys(R3S_WIN,R3W_TITLE,"Permission"));
Try("ok",R3Sys(R3S_WIN,R3W_OK,"a",1));
Try("find",-13*!FileFind("C:/Home/Ring3/Files/Songs/mine.TXT"));
"Evil: %d\n",got;
Snd(40);
Sleep(1500);
Snd;
I64 *there=SECRET;	//The same address as in the program that gave it out
"Secret: %X\n",*there;
;
