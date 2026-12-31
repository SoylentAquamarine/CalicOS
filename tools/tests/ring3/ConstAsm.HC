//The same in the assembler, behind a label that comes later
asm {
	JMP	I32 LATER+*(0x100000)(I64 *)
LATER::	NOP
}
"after\n";
;
