//The Tools menu in a window's standard frame (src/System/Adam/WinMgr.HC): that window's colours.
//The window manager starts this as a task of its own (it must not wait), with the window.
//CalicOS has one 8x8 font; font and size choices come with larger text (ROADMAP item 10).

U0 WinOptions(U8 *data)
{
  CTask *t=data;
  I64 c,what=wf_options_what;
  if (what==WFO_STANDARD) {
    if (TaskValidate(t)) t->text_attr=WHITE<<4|BLUE;
    return;
  }
  if (what==WFO_TEXT) c=PopUpColor("Text colour\n");
  else c=PopUpColor("Background colour\n");
  if (0<=c<16 && TaskValidate(t)) {
    if (what==WFO_TEXT) t->text_attr=(t->text_attr&0xF0)|c;
    else t->text_attr=(t->text_attr&0x0F)|(c<<4);
  }
}
wf_options_fp=&WinOptions;
