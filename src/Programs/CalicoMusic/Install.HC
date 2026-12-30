if (!FileFind("~/CalicoMusic",,FUF_JUST_DIRS)) {
  DirMk("~/CalicoMusic");
  //Songs saved before Calico Music got this name. The old folder stays.
  if (FileFind("~/Psalmody",,FUF_JUST_DIRS))
    CopyTree("~/Psalmody","~/CalicoMusic");
}
