//Tools > Options in a window's standard frame (src/System/Adam/WinMgr.HC): that window's colours.
//The window manager starts this as a task of its own (it must not wait), with the window.
//CalicOS has one 8x8 font; font and size choices come with larger text (ROADMAP item 10).

U0 WinOptions(U8 *data)
{
  CTask *t=data;
  I64 i,c;
  while (TaskValidate(t)) {
    i=PopUpPickLst("Background colour\0Text colour\0Standard colours\0Done\0");
    if (!TaskValidate(t)) break;
    if (i==0) {
      c=PopUpColor("Background colour");
      if (0<=c<16) t->text_attr=(t->text_attr&0x0F)|(c<<4);
    } else if (i==1) {
      c=PopUpColor("Text colour");
      if (0<=c<16) t->text_attr=(t->text_attr&0xF0)|c;
    } else if (i==2)
      t->text_attr=WHITE<<4|BLUE;
    else
      break;
  }
}
wf_options_fp=&WinOptions;
