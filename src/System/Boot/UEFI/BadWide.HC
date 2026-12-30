// Must fail: half of a surrogate pair is not a character.
U16i *Name()
{
  return L"bad \uD800 name";
}
#include "::/System/Boot/UEFI/Hello.HC"
