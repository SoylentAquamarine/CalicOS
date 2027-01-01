//Term.HC - what a person types at a command line in ring 3, before it is compiled. In Host.HC
//Only for lines from the keyboard (or given to R3Shell): a program has no call that leads here.

U8 *R3TermLine(CR3Win *w)
{//Ask for a line, as the command line in ring 0 does (CmdLinePmt). Shift-Esc closes the window
  U8 *pmt=MStrPrint("%Q>",w->cwd),*line;
  LBts(&Fs->task_flags,TASKf_CMD_LINE_PMT);
  try
    line=GetStr(pmt,,GSF_SHIFT_ESC_EXIT);
  catch {//Ctrl-Alt-C: R3Line ends, and the loop starts again
    LBtr(&Fs->task_flags,TASKf_CMD_LINE_PMT);
    Free(pmt);
  }
  LBtr(&Fs->task_flags,TASKf_CMD_LINE_PMT);
  Free(pmt);
  return line;
}
