//Loop.HC - asks at once, for pick_vm.py to end it in the middle
U0 Busy2(I64) {while (TRUE) {PickInfo(1); Sleep(1);}}
Spawn(&Busy2);
if (PickGiven) FileWrite("given.TXT","1",1);
while (TRUE) PickSave("loop.TXT",1);
