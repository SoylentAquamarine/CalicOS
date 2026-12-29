U0 GrSizeInit()
{//The drawing size: the one asked for in VIDEO.TXT (f[8],f[9], from the loader), else the UEFI
//screen's own; never larger than the screen, in whole 8x8 text cells, at most 1920x1200. The
//display driver enlarges a smaller picture to fill the screen (GrDisp.HC).
//640x480 for old BIOS (VGA) start, or when the loader sets mode bit 0 (VIDEO.TXT "scaled").
  U32 *f=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	46*sizeof(CMemE820);
  I64 w,h;
  gr_width=640;
  gr_height=480;
  if (f[0]!='TEFI' || f[1]&1) return;
  w=f[4];
  h=f[5];
  if (f[8]>=640 && f[9]>=480 && f[8]<=w && f[9]<=h) {
    w=f[8];
    h=f[9];
  }
  w&=~7;
  h&=~7;
  if (w>1920) w=1920;
  if (h>1200) h=1200;
  if (w<640 || h<480) return;
  gr_width=w;
  gr_height=h;
}

U8 *raw_efi_fb=NULL;
I64 raw_efi_state=0,raw_efi_pitch=0,raw_efi_s=1,raw_efi_x0=0,raw_efi_y0=0;

Bool RawEfiInit()
{//Find the framebuffer the UEFI loader left after the E820 table.
  U32 *f;
  I64 w,h,sy;
  if (raw_efi_state) return raw_efi_state==1;
  if (!dev.uncached_alias) return FALSE;
  raw_efi_state=2;
  f=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	46*sizeof(CMemE820);
  if (f[0]!='TEFI') return FALSE;
  w=f[4]; h=f[5]; raw_efi_pitch=f[6]*4;
  if (w<gr_width || h<gr_height || f[3] || f[2]+raw_efi_pitch*h>0x100000000)
    return FALSE;
  raw_efi_s=w/gr_width;
  sy=h/gr_height;
  if (sy<raw_efi_s) raw_efi_s=sy;
  raw_efi_x0=(w-gr_width*raw_efi_s)/2;
  raw_efi_y0=(h-gr_height*raw_efi_s)/2;
  raw_efi_fb=dev.uncached_alias+f[2];
  MemSetU32(raw_efi_fb,0,raw_efi_pitch/4*h);
  raw_efi_state=1;
  return TRUE;
}

U0 RawEfiCell(I64 row,I64 col)
{//One 8x8 cell of text.raw_scrn_image -> framebuffer, white on black.
  I64 i,k,j,m,b,s=raw_efi_s;
  U32 v,*p;
  U8 *src=text.raw_scrn_image+col+row*FONT_HEIGHT*(gr_width/8);
  for (i=0;i<FONT_HEIGHT;i++) {
    b=src[i*(gr_width/8)];
    for (k=0;k<8;k++) {
      if (b&(0x80>>k))
	v=0xFFFFFF;
      else
	v=0;
      for (j=0;j<s;j++) {
	p=raw_efi_fb+(raw_efi_y0+(row*FONT_HEIGHT+i)*s+j)*raw_efi_pitch+
	      (raw_efi_x0+(col*8+k)*s)*4;
	for (m=0;m<s;m++)
	  p[m]=v;
      }
    }
  }
}

U0 RawEfiAll()
{
  I64 r,c;
  for (r=0;r<gr_height/FONT_HEIGHT;r++)
    for (c=0;c<gr_width/8;c++)
      RawEfiCell(r,c);
}

U0 RawPutChar(I64 ch)
{/*For RAW output during boot and in debugger.

See $LK,"GrUpdateTextFG",A="MN:GrUpdateTextFG"$ for
the normal scrn text output routine.

See also $LK,"GrUpdateScrn",A="MN:GrUpdateScrn"$().
*/
  I64 i,row,col;
  U8 *ptr,*ptr1,*ptr2;

  if (!(text.raw_flags&RWF_SHOW_DOLLAR)) {
    if (ch=='$$') {
      if (text.raw_flags&RWF_IN_DOLLAR) {
	text.raw_flags&=~RWF_IN_DOLLAR;
	if (!(text.raw_flags & RWF_LAST_DOLLAR)) {
	  text.raw_flags&=~RWF_LAST_DOLLAR;
	  return;
	}
      } else {
	text.raw_flags|=RWF_IN_DOLLAR|RWF_LAST_DOLLAR;
	return;
      }
    }
    text.raw_flags&=~RWF_LAST_DOLLAR;
    if (text.raw_flags&RWF_IN_DOLLAR)
      return;
  }
  if (ch=='\t') {
    RawPutChar(CH_SPACE);
    while (text.raw_col & 7)
      RawPutChar(CH_SPACE);
  } else if (ch==CH_BACKSPACE) {
    text.raw_col--;
    RawPutChar(CH_SPACE);
    text.raw_col--;
  } else if (ch=='\n') {
    RawPutChar(CH_SPACE);
    while (text.raw_col % text.cols)
      RawPutChar(CH_SPACE);

  } else if (Bt(char_bmp_displayable,ch)) {
    row=text.raw_col/text.cols%text.rows;
    col=text.raw_col%text.cols;
    if (!Bt(&sys_run_level,RLf_VGA)) { //if text mode
      if (text.raw_flags&RWF_SCROLL && text.raw_col && !row && !col) {
	MemCpy(text.vga_text_alias,text.vga_text_alias+text.cols*2,
	      text.cols*(text.rows-1)*2);
	MemSet(text.vga_text_alias+text.cols*(text.rows-1)*2,0,text.cols*2);
	text.raw_col-=text.cols;
	row=text.rows-1;
      }
      ptr=text.vga_text_alias+(row*text.cols+col)*2;
      ptr[0]=ch;
      ptr[1]=BLACK<<4+WHITE;
    } else {
      OutU8(VGAP_IDX,VGAR_MAP_MASK);
      OutU8(VGAP_DATA,0x0F); //All planes -- WHITE
      if (text.raw_flags&RWF_SCROLL && text.raw_col && !row && !col) {
//Scroll cached image
	MemCpy(text.raw_scrn_image,
	      text.raw_scrn_image+gr_width*FONT_HEIGHT>>3,
	      gr_width*(gr_height-FONT_HEIGHT)>>3);
	MemSet(text.raw_scrn_image+gr_width*(gr_height-FONT_HEIGHT)>>3,0,
	      gr_width*FONT_HEIGHT>>3);

	MemCpy(text.vga_alias,text.raw_scrn_image,gr_width*gr_height>>3);
	if (RawEfiInit) RawEfiAll;
	text.raw_col-=text.cols;
	row=text.rows-1;
      }
      PUSHFD
      CLI
      ptr=ptr1=col+row*gr_width*FONT_HEIGHT>>3;
      ptr+=text.vga_alias;
      ptr1+=text.raw_scrn_image; //Write to cached image as well
      ptr2=&text.font[ch&255];
      for (i=0;i<FONT_HEIGHT;i++) {
	*ptr=*ptr1=rev_bits_table[*ptr2++];
	ptr+=gr_width>>3;
	ptr1+=gr_width>>3;
      }
      if (RawEfiInit) RawEfiCell(row,col);
      POPFD
    }
    text.raw_col++;
  }
}

U0 VGAFlush()
{//Flush winmgr vga cache, so updates whole scrn.
  LBts(&sys_semas[SEMA_FLUSH_VGA_IMAGE],0);
}

U0 WinDerivedValsUpdate(CTask *task)
{//Those things calculated from other variables.
  if (!task) task=Fs;
  //Assert: This is called with TASKf_TASK_LOCK set
  PUSHFD
  CLI
  task->win_width =task->win_right-task->win_left+1;
  task->win_height=task->win_bottom-task->win_top+1;
  task->pix_left	=FONT_WIDTH*task->win_left;
  task->pix_right	=FONT_WIDTH*(task->win_right+1)-1;
  task->pix_width	=task->pix_right-task->pix_left+1;
  task->pix_top		=FONT_HEIGHT*task->win_top;
  task->pix_bottom	=FONT_HEIGHT*(task->win_bottom+1)-1;
  task->pix_height	=task->pix_bottom-task->pix_top+1;
  POPFD
}

Bool WinInside(I64 x,I64 y,CTask *task=NULL,I64 border=0)
{//Is pixel (x,y) inside task's win? Border to FONT_WIDTH.
  if (!task) task=Fs;
  if (TaskValidate(task) && Bt(&task->display_flags,DISPLAYf_SHOW)) {
    if (Bt(&task->display_flags,DISPLAYf_NO_BORDER))
      border=0;
    if (task->pix_left-border<=x<=task->pix_right+border &&
	  task->pix_top-border<=y<=task->pix_bottom+border)
      return TRUE;
  }
  return FALSE;
}
