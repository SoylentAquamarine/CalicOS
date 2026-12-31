//GrBox.HC - boxes, raised edges and lines of text in the theme's colours: window frames, the desktop's
//programs and, in ring 3, programs of their own (Ring3/GrLib.HC)

U0 WFBox(CDC *dc,I64 x,I64 y,I64 w,I64 h,I64 c)
{//c: one of the 16 colours or a theme colour, GrTheme.HC
  ThRect(dc,x,y,w,h,c);
}

U0 WFBevel(CDC *dc,I64 x,I64 y,I64 w,I64 h,Bool down=FALSE)
{
  I64 a=TH_LIGHT,b=TH_FRAME;
  if (down) {
    a=TH_SHADOW;
    b=TH_LIGHT;
  }
  WFBox(dc,x,y,w,1,a);
  WFBox(dc,x,y,1,h,a);
  WFBox(dc,x,y+h-1,w,1,b);
  WFBox(dc,x+w-1,y,1,h,b);
}

U0 WFPrint(CDC *dc,I64 x,I64 y,U8 *s,I64 max_w,I64 c=TH_BUTTON_TEXT)
{//Smooth text, as much as fits in max_w pixels.
  U8 buf[STR_LEN];
  I64 n=MinI64(STR_LEN-1,GrSmoothFit(s,max_w,FALSE));
  MemCpy(buf,s,n);
  buf[n]=0;
  GrSmooth(dc,x,y,buf,c,FALSE);
}
;
