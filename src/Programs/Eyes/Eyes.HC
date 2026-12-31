#help_index "Programs"
//Eyes.HC - two eyes that follow the pointer. A small first example of a program in a window:
//
//- Eyes() sets the window up and waits for a key. It draws nothing itself.
//- EyesDraw() draws. The window manager calls it for every picture, about 30 times a second,
//  because Fs->draw_it points to it. So it must be quick, and never wait.
//- The drawing fits itself to the window, whatever its size. Drag the window's corner to see it.

U0 EyesOval(CDC *dc,I64 x,I64 y,I64 rx,I64 ry,I64 color)
{//A filled oval around (x,y), rx dots to each side and ry up and down: one line at a time
  I64 j,half;
  for (j=-ry;j<=ry;j++) {
    half=rx*Sqrt(1.0-j*j/ToF64(ry*ry+1));
    WFBox(dc,x-half,y+j,2*half+1,1,color);
  }
}

U0 EyesOne(CDC *dc,I64 x,I64 y,I64 rx,I64 ry,F64 px,F64 py)
{//One eye around (x,y) that looks at (px,py)
  F64 dx=px-x,dy=py-y,far,room_x=rx*0.55,room_y=ry*0.55;
  EyesOval(dc,x,y,rx,ry,BLACK);
  EyesOval(dc,x,y,rx*9/10,ry*9/10,WHITE);
  //How far away is that, if the white of the eye is 1? Farther than its edge: stay at the edge.
  far=Sqrt(Sqr(dx/room_x)+Sqr(dy/room_y));
  if (far>1) {
    dx/=far;
    dy/=far;
  }
  EyesOval(dc,x+dx,y+dy,rx/4,ry/4,BLACK);
}

U0 EyesDraw(CTask *task,CDC *dc)
{
  I64 w=task->pix_width,h=task->pix_height,rx=w/4-4,ry=h/2-4;
  WFBox(dc,0,0,w,h,TH_WINDOW);
  if (rx<8 || ry<8)
    return;			//Too small for eyes
  //The pointer's place on the screen, less the window's: its place in the window
  EyesOne(dc,w/4,h/2,rx,ry,ms.pos.x-task->pix_left,ms.pos.y-task->pix_top);
  EyesOne(dc,w-w/4,h/2,rx,ry,ms.pos.x-task->pix_left,ms.pos.y-task->pix_top);
}

public U0 Eyes()
{
  I64 ch;
  SettingsPush;			//SettingsPop puts the window back as it was
  WinBorder(ON);
  WinTallNew;
  WinTitle("Eyes");
  DocCursor;			//No text cursor, no text
  DocClear;
  DocScroll;
  WinSize(48,70,8,20);		//Left, right, top, bottom, in letters
  Fs->draw_it=&EyesDraw;
  do
    ch=GetChar(,FALSE);
  while (ch!=CH_ESC && ch!=CH_SHIFT_ESC);
  SettingsPop;
}
