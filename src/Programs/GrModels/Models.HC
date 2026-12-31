#define VERTICES_NUM 1024
#define TRIS_NUM 1024

extern U8 *ManGen();
extern U8 *BallGen();

U8 *model;
F64 model_angle;

U0 ModelDraw(CTask *task,CDC *dc)
{
  DCDepthBufAlloc(dc);
  dc->ls.x=10000;
  dc->ls.y=63000;
  dc->ls.z=15000;
  Sprite3YB(dc,task->pix_width/2,task->pix_height/2,0,model,model_angle);
  dc->color=BLUE;
  GrPrint(dc,8,8,"Left/Right turn    Space spin/pause    Enter keep    Shift-Esc cancel");
}

Bool ModelPreview(U8 *sprite)
{
  I64 ch,sc;
  Bool spin=TRUE;
  model=sprite;
  model_angle=0;
  Fs->draw_it=&ModelDraw;
  while (TRUE) {
    Refresh;
    if (ScanKey(&ch,&sc)) {
      if (ch==CH_SHIFT_ESC || ch==CH_ESC || ch=='\n') break;
      if (ch==CH_SPACE) spin=!spin;
      if (sc.u8[0]==SC_CURSOR_LEFT || sc.u8[0]==SC_CURSOR_RIGHT) {
	spin=FALSE;
	if (sc.u8[0]==SC_CURSOR_LEFT) model_angle-=0.25;
	else model_angle+=0.25;
      }
    }
    if (spin) model_angle+=0.04;
  }
  Fs->draw_it=NULL;
  Refresh;
  if (ch==CH_SHIFT_ESC) return FALSE;
  "%h7c",'\n';
  if (!DocMesh(sprite)) {
    PopUpOk("Cannot insert this mesh. Keep coordinates within 4096.");
    return FALSE;
  }
  "%h7c",'\n';
  return TRUE;
}

U0 Models()
{
  WinMax;
  DocClear;
  switch (R3Pick("Make a CSprite model to cut and paste\n",NULL,"Man\nBall\n")) {
    case 0: Free(ManGen); break;
    case 1: Free(BallGen); break;
  }
}
