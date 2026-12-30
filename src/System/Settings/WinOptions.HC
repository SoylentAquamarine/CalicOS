//The Tools menu in a window's standard frame (src/System/Adam/WinMgr.HC): that window's colours
//and text size, and whether new windows get them too.
//The window manager starts this as a task of its own (it must not wait), with the window.
//There are two sizes, 8x8 and 8x16 letters. See WinTall. The larger ones are bold or light: one
//choice for all windows, kept at once.

U0 WinOptions(U8 *data)
{
  CTask *t=data;
  I64 c,what=wf_options_what;
  if (what==WFO_STANDARD) {
    if (TaskValidate(t)) t->text_attr=WHITE<<4|BLUE;
    return;
  }
  if (what==WFO_TALL) {
    if (TaskValidate(t)) LBtc(&t->display_flags,DISPLAYf_TALL_TEXT);
    return;
  }
  if (what==WFO_LIGHT) {
    wf_light=!wf_light;
    GrTallFont(wf_light);
    SetNumPut("light_letters",wf_light);
    return;
  }
  if (what==WFO_KEEP) {
    if (TaskValidate(t)) {
      wf_new_attr=t->text_attr&0xFF;
      wf_new_tall=Bt(&t->display_flags,DISPLAYf_TALL_TEXT);
      SetNumPut("win_colours",wf_new_attr);
      SetNumPut("win_large_text",wf_new_tall);
    }
    return;
  }
  if (what==WFO_TEXT) c=PopUpColor("Text colour\n");
  else c=PopUpColor("Background colour\n");
  if (0<=c<16 && TaskValidate(t)) {
    if (what==WFO_TEXT) t->text_attr=(t->text_attr&0xF0)|c;
    else t->text_attr=(t->text_attr&0x0F)|(c<<4);
  }
}
wf_new_attr=SetNum("win_colours",WHITE<<4|BLUE,0,255);
wf_new_tall=SetNum("win_large_text",TRUE,0,1);
if (wf_light=SetNum("light_letters",FALSE,0,1))
  GrTallFont(TRUE);
wf_options_fp=&WinOptions;
