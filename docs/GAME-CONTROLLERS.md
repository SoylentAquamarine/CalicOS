# Game controllers

**Experimental.** Works with pretended controllers in QEMU. No real one has been tried yet.

Asked for by Steve, 30 December 2026: hobbyists should be able to use controllers that look and feel like the old ones, for the [old computers](OLD-COMPUTERS.md) and the games.

## What should work

One driver, `src/System/Kernel/BlkDev/UsbPad.HC`, for everything that follows the USB standard for game controllers (HID). The device describes its own axes and buttons, so it needs no list of models.

| Kind | How it appears |
|---|---|
| USB joysticks and gamepads that follow the standard | Sticks, cross, up to 32 buttons |
| Adapters for old 9-pin controllers, such as the [2600-daptor](https://www.2600-daptor.com/) | Joystick: axes X and Y, button 1. Paddles: the same two axes, one paddle each. Keypad: buttons 1 to 12 |
| Adapters for two controllers | Two controllers |
| Steering wheels that follow the standard | Wheel is X, accelerator Z, brake Rz. Not tried at all |

The Atari CX40, the Commodore 64's joysticks and many others share the same 9-pin plug, so one adapter serves several of the old computers.

**Not yet:** Xbox controllers (their own way of talking), Nintendo's (they want a greeting first), Bluetooth ones, rumble, and devices that show two controllers as two separate USB functions (only the first is used). On USB 1 and 2 controllers, such as the MacBook's, plug it in before starting.

**To test one:** Settings > Controllers. The stick and the buttons light up as you move them. For a report, add the lines with "USB game controller" from the start-up log.

## For programs

```
I64 i;
for (i=0;i<PAD_MAX;i++)
  if (pads[i].on) {
    if (pads[i].dir&PADF_LEFT) ...	//The stick or the cross, whichever is used
    if (Bt(&pads[i].btns,0)) ...	//Button 1
    pads[i].ax[0];			//X: -32768 to 32767. For paddles
  }
```

`CPad` in `KernelA.HH` has the rest.

## Next

- [ ] A real controller, and a real adapter with a joystick, paddles, the driving controller and the keypad
- [ ] The games: joystick as arrow keys and space, with a switch, so the old ones work without a change. Not for paddles: those never rest in the middle
- [ ] Choose which button does what
- [ ] Xbox controllers

## How it was tested

`tools/tests/usb_pad.py` pretends to be a controller and plugs into QEMU over the usbredir protocol. Seen on 30 December 2026, stage 1 build: an adapter on USB 3 and UHCI, a gamepad on USB 3, OHCI and UHCI, a double adapter on USB 3; pulling it out and plugging it in again on USB 3. The mouse (a USB tablet) kept working. An automatic test, `tools/tests/pad_vm.py`, checks sticks and buttons behind xHCI, UHCI, OHCI and EHCI: all right on 30 December 2026, two-stage build. No real controller yet.

Two faults found on the way. A joystick was taken for a drawing tablet and would have moved the mouse pointer. And OHCI, UHCI and EHCI read only the first 8 bytes of a message, too few for many gamepads.
