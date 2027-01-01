//Plays until it is stopped from outside. Writes down whether it got a stream
I16 *pcm=CAlloc(4*2048);
CSoundStream *t;
I64 i;
U0 FileAdd(U8 *name,U8 *st)
{
  U8 *old=FileRead(name),*new;
  if (!old) old="";
  new=MStrPrint("%s%s",old,st);
  FileWrite(name,new,StrLen(new));
}
U0 Play()
{
  U8 *st;
  for (i=0;i<4096;i++) pcm[i]=3000;
  t=SoundStreamNew(32768);
  st=MStrPrint("%d\n",t!=NULL);
  FileAdd("got.TXT",st);
  while (t) {
    if (!SoundPut(t,pcm,2048)) Sleep(10);
  }
}
Play;
;
