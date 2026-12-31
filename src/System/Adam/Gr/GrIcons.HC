//Icons shaded in full colour, for the desktop and the Files window. Only call these when
//Gr32On is TRUE; every caller keeps its own 16-colour drawing for VGA.

public U0 GrShadeBox(CDC *dc,I64 x,I64 y,I64 w,I64 h,U32 top,U32 bottom,U32 edge)
{//A box shaded from top to bottom, with a line around it.
  Gr32Rect(dc,x,y,w,1,edge);
  Gr32Rect(dc,x,y+h-1,w,1,edge);
  Gr32Rect(dc,x,y+1,1,h-2,edge);
  Gr32Rect(dc,x+w-1,y+1,1,h-2,edge);
  Gr32VGrad(dc,x+1,y+1,w-2,h-2,top,bottom);
}

public U0 GrIconFolder(CDC *dc,I64 x,I64 y)
{//36 x 29
  GrShadeBox(dc,x,y,16,10,0xE8B84A,0xC8902A,0x7A5210);	//the tab
  GrShadeBox(dc,x,y+4,36,25,0xD9A036,0xB97F1E,0x7A5210);	//the back
  GrShadeBox(dc,x+3,y+7,30,14,0xFFFFFF,0xDDE4EC,0x9AA4B0);	//paper
  GrShadeBox(dc,x,y+11,36,18,0xFFE79A,0xEDB546,0x7A5210);	//the front
  Gr32Rect(dc,x+1,y+12,34,1,0xFFF6D2);
}

public U0 GrIconSheet(CDC *dc,I64 x,I64 y,I64 w,I64 h)
{//A sheet of paper with a folded corner and lines of text.
  I64 i;
  GrShadeBox(dc,x,y,w,h,0xFFFFFF,0xDFE6EE,0x5C6670);
  for (i=0;i<7;i++) {	//the corner
    Gr32Rect(dc,x+w-7+i,y,7-i,1,0xC2CCD6);
    Gr32Rect(dc,x+w-7+i,y+i,1,1,0x5C6670);
    Gr32Rect(dc,x+w-7,y+i,i,1,0xC2CCD6);
  }
  Gr32Rect(dc,x+4,y+8,w-9,2,0x2F62B8);
  for (i=13;i<h-4;i+=5)
    Gr32Rect(dc,x+4,y+i,w-9,2,0x9AA6B4);
}
