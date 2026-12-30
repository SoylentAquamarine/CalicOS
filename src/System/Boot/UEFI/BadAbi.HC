U64i Native(U64i arg)
{
  return arg;
}

U0 BadAssignment()
{
  U64i efiapi (*callback)(U64i value);
  callback=&Native;
}
#include "::/System/Boot/UEFI/Hello.HC"
