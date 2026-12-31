//Use the original files only until the first save. The marker selects the last complete set.

U0 BgtPaths(I64 slot)
{
  if (slot==1) {
    bgt_string_file="A/Strs.txt";
    bgt_accts_file="A/Accts.txt";
    bgt_data_file="A/Bgt.DATA";
  } else {
    bgt_string_file="B/Strs.txt";
    bgt_accts_file="B/Accts.txt";
    bgt_data_file="B/Bgt.DATA";
  }
}

Bool BgtOpen()
{
  U8 *slot;
  I64 status;
  if (FileFind("Current")) {
    if (!(slot=FileRead("Current"))) return FALSE;
    bgt_slot=*slot-'0';
    Free(slot);
    if (bgt_slot!=1 && bgt_slot!=2) return FALSE;
    BgtPaths(bgt_slot);
    return TRUE;
  }
  bgt_slot=0;
  status=FileStatus("~/Budget");
  if (status<0 && R3Pick("Previous budget unavailable. Saving a new one ends automatic import.\n",
	NULL,"Close and retry later\nStart empty\n")!=1) return FALSE;
  bgt_accts_file="Accts.DD.Z";
  bgt_string_file=bgt_data_file=NULL;
  if (status==TRUE) {
    status=FileStatus("~/Budget/Accts.DD.Z");
    if (status<0) return FALSE;
    if (status) bgt_accts_file="~/Budget/Accts.DD.Z";
    status=FileStatus("~/Budget/Bgt.DATA.Z");
    if (status<0) return FALSE;
    if (status) {
      bgt_string_file="~/Budget/Strs.DD.Z";
      bgt_data_file="~/Budget/Bgt.DATA.Z";
    }
  }
  return TRUE;
}

Bool BgtSave()
{
  I64 slot=1;
  if (bgt_slot==1) slot=2;
  BgtPaths(slot);
  if (!BgtAcctsWrite || !BgtDataWrite) return FALSE;
  if (slot==1) return FileWrite("Current","1",1);
  return FileWrite("Current","2",1);
}
