U0 TCDraw(CTask *task,CDC *dc)
{
  I64 i;
  Gr32VGrad(dc,0,0,task->pix_width,task->pix_height,0x102060,0x60A0E0);
  Gr32HGrad(dc,10,10,task->pix_width-20,24,0x000080,0x1084D0);
  dc->color=WHITE;
  GrPrint(dc,16,18,"Full colour: %d",Gr32On);
  for (i=0;i<256;i++) Gr32Rect(dc,10+i*2,50,2,40,i<<16|(255-i)<<8|128);
  for (i=0;i<256;i++) Gr32Rect(dc,10+i*2,100,2,40,i*0x010101);
}
U0 TCDemo()
{
  SettingsPush;
  WinHorz(20,90);WinVert(10,40);
  Fs->draw_it=&TCDraw;
  DocClear;
  "\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n  Press a key to close.\n";
  PressAKey;
  SettingsPop;
}
TCDemo;
