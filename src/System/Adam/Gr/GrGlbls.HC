#help_index "Graphics"

#include "GrCls"
//See $LK,"RLf_VGA",A="FF:::/System/Kernel/KStart16.HC,RLf_VGA"$
//See $LK,"SysGrInit",A="MN:SysGrInit"$()
//Allows consts to be used instead of vars.
//CalicOS: the drawing size is the kernel's gr_width x gr_height (the screen's own).
CHashExport *gr_size_sym=HashFind("gr_width",adam_task->hash_table,HTT_EXPORT_SYS_SYM);;
if (gr_size_sym) DefinePrint("GR_WIDTH","%d",*gr_size_sym->val(I64 *));;
gr_size_sym=HashFind("gr_height",adam_task->hash_table,HTT_EXPORT_SYS_SYM);;
if (gr_size_sym) DefinePrint("GR_HEIGHT","%d",*gr_size_sym->val(I64 *));;
HashPublic("GR_WIDTH",HTT_DEFINE_STR);;
HashPublic("GR_HEIGHT",HTT_DEFINE_STR);;

#help_index "Char;TextBase Layer/Char"
DefinePrint("TEXT_ROWS","%d",text.rows);;;
HashPublic("TEXT_ROWS",HTT_DEFINE_STR);;;
DefinePrint("TEXT_COLS","%d",text.cols);;;
HashPublic("TEXT_COLS",HTT_DEFINE_STR);;;
