//The size would be read from the kernel's memory
I64 a[*(0x100000)(I64 *)&3+1];
"after %d\n",sizeof(a);
;
