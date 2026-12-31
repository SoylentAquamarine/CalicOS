//Loads the hardware layer and every driver, finds the devices and starts the sound card.
//Use: Adam("#include \"::/System/Drivers/MakeDrivers\";");
//Load it once. To look for devices again: SoundStop;HwScan;SoundStart;
Cd(__DIR__);;
#include "../Settings/MakeSettings"
Cd(__DIR__);;
#include "HwBus"
#include "Sound"
#include "SB16"
#include "AC97"
#include "HDA"
#include "ES1370"
#include "E1000"
#include "E100"
#include "PCnet"
#include "VirtioNet"
#include "RTL8168"
#include "RTL8139"
#include "NE2000"
#include "Tulip"
#include "Vmxnet3"
#include "NForce"
#include "Scsi"
#include "VirtioPci"
#include "VirtioSnd"
#include "VirtioScsi"
#include "VirtioBlk"
#include "VirtioInput"
#include "LsiMpt"
#include "Pvscsi"
#include "MegaRaid"
#include "Sdhci"
#include "BusLogic"
#include "HwWin"
#include "SoundWin"
#include "Battery"
#include "DispWin"
#include "../Help/MakeHelp"
Cd(__DIR__);;
HwScan;
VirtioScsiFind;	//SCSI adapters: their disks get letters from L up
VirtioBlkFind;
VirtioInputFind;
LsiMptFind;
PvscsiFind;
MegaRaidFind;
SdhciFind;
BusLogicFind;
SoundStart;
