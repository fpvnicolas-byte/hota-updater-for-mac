# HOTA D6-series firmware update protocol

This describes how a host computer updates the firmware of a HOTA D6-series charger over USB. It was worked out by observing the behaviour of the official Windows updater (HTLoader V2.0.6) for interoperability, and then confirmed by flashing one D6 Pro with the app in this repository.

Confidence levels used below:

- **Confirmed**: exercised successfully against a real D6 Pro.
- **Observed**: seen in the official tool's behaviour or in firmware files, not independently exercised.
- **Unknown**: not determined.

All multi-byte integers are little-endian.

## Transport

- USB HID, vendor ID `0x0483`, product ID `0x5750` (a generic STMicroelectronics ID). **Confirmed.**
- The official tool additionally requires HID usage page `0x8C`, usage `0x06`. **Observed.** The app here matches on VID/PID only and validates the device by its reply.
- Host to device: 64-byte output reports, report ID 0. A frame longer than 64 bytes is split across consecutive reports; the last report is zero-padded. **Confirmed.**
- Device to host: input reports, treated as a byte stream. Bytes outside a frame are ignored. **Confirmed.**

The charger answers the info command both in its bootloader and while running its normal firmware. **Confirmed** (D6 Pro). Erase, write and verify are bootloader commands; how the running firmware reacts to them is **unknown**, so do not send them outside the bootloader.

### Entering the bootloader

With the USB cable connected and the host already polling, hold the **CH** button while applying power. The display stays off. If no host talks to the bootloader shortly after power-on, the charger continues to its normal firmware. **Confirmed** (D6 Pro); the exact time window is unknown.

## Frame format

```
55 55 55 | B0 B1 LEN | DATA[LEN] | SUM_LO SUM_HI
```

- Preamble: three `0x55` bytes.
- Host to device: `B0 = 0x11`, `B1 = 0x20`. **Confirmed.**
- Device to host: the official tool requires `B1 = 0x11` and does not check `B0`. **Observed.**
- `LEN`: number of bytes in `DATA` (0 to 255).
- `SUM`: 16-bit sum of `B0`, `B1`, `LEN` and every `DATA` byte.

### Byte stuffing

So that the preamble cannot appear inside a frame, the sender inserts a `0x11` byte after every second consecutive `0x55` in the sequence `B0 B1 LEN DATA SUM_LO`. The run counter resets after each insertion and on any non-`0x55` byte. The receiver drops the byte that follows two consecutive `0x55` bytes.

The official tool does not apply stuffing after `SUM_HI`, which is the last byte of the frame. **Observed.**

## Commands

`DATA[0]` is the command. The reply to a command carries the same value in its own `DATA[0]`.

| Cmd | Name | Request `DATA` | Official tool's timeout |
|---|---|---|---|
| `0x20` | Info | `20` | 1000 ms, up to 3 tries |
| `0x30` | Erase | `30 00 00 00` + address (u32) + size (u32) | polls up to 30 × 500 ms |
| `0x32` | Write | `32 00 00 00` + address (u32) + length (u32) + 224 data bytes | 10 s for the first block, 5 s after |
| `0x33` | Verify | `33 00 00 00` + address (u32) + size (u32) | 500 ms |
| `0x21` | Reboot | `21` | 500 ms, up to 3 tries |

- Erase and Verify take the load address and image size from the firmware file header.
- Write always sends a 236-byte `DATA` (12-byte header plus 224 bytes). `length` is the number of valid bytes, which is 224 except in the last block; the rest is padding. The address advances by `length` each block.
- The three bytes after the command are padding. The official tool leaves them uninitialised; zeros work. **Confirmed.**

### Update sequence (Confirmed on D6 Pro)

1. Info, then check the reply against the firmware file (see below).
2. Erase.
3. Write, block by block, waiting for each reply.
4. Verify.
5. Reboot. The charger re-enumerates running the new firmware.

## Info reply

Offsets are into the reply's `DATA`. The reply is at least `0x5C` bytes.

| Offset | Size | Meaning |
|---|---|---|
| `0x00` | 1 | `0x20` |
| `0x04` | 3 | Version of the *other* program: patch, minor, major |
| `0x18` | 40 | Manufacturer string, NUL-padded |
| `0x40` | 20 | Model family string, NUL-padded (`D6 Series`) |
| `0x54` | 1 | Hardware version, major |
| `0x55` | 1 | Hardware version, minor |
| `0x56` | 1 | *Own* version, major |
| `0x57` | 1 | *Own* version, minor |
| `0x58` | 2 | Hardware version, patch |
| `0x5A` | 2 | *Own* version, patch |

"Own" is the version of whichever program is answering; "other" is the program it is not. Two replies from the same D6 Pro:

| Answering program | Own (`0x56`…) | Other (`0x04`…) |
|---|---|---|
| Bootloader, before the update | 1.0.4 | 1.0.52 (installed firmware) |
| Firmware, after the update | 1.0.53 | 0.0.4 (bootloader) |

This interpretation is inferred from those two replies. It is the only evidence for telling the two modes apart, and the app's rule ("other" major version non-zero means bootloader) rests on it. Whether another field distinguishes the modes more reliably is **unknown**.

The model family string does not identify the exact model. A D6 Pro reports `D6 Series`.

## Firmware file (`.prg`)

A `0x5C`-byte header followed by the image.

| Offset | Size | Meaning |
|---|---|---|
| `0x00` | 4 | Zero in all files seen |
| `0x04` | 4 | Load address, `0x08008000` |
| `0x08` | 4 | Image size in bytes |
| `0x0C` | 4 | CRC of the image |
| `0x10` | 4 | Magic `0x12345678` |
| `0x14` | 40 | Manufacturer string |
| `0x3C` | 20 | Model family string |
| `0x50` | 1 | Hardware version, major |
| `0x51` | 1 | Hardware version, minor |
| `0x52` | 1 | Firmware version, major |
| `0x53` | 1 | Firmware version, minor |
| `0x54` | 2 | Hardware version, patch |
| `0x56` | 2 | Firmware version, patch |
| `0x58` | 4 | CRC of header bytes `0x00`–`0x57` |

The image is sent to the charger exactly as stored. Its contents are not plain machine code and appear to be encrypted; this project does not attempt to decode them.

Because the image loads at `0x08008000`, the bootloader occupies the flash below that address and is not overwritten by an update.

### CRC

CRC-32 with polynomial `0x04C11DB7`, initial value `0xFFFFFFFF`, no bit reflection and no final XOR (CRC-32/MPEG-2), computed over 32-bit little-endian words, as the STM32 hardware CRC unit does. A trailing group of 1 to 3 bytes is packed into the low bytes of a final word. **Confirmed** against the D6 Pro 1.0.53 file for both header and image CRC.

### Checks the official tool makes before flashing (Observed)

- Header CRC and image CRC are valid, and the load address is `0x08008000`.
- The 40-byte manufacturer field equals the one in the info reply.
- Info `0x55` equals header `0x51`, and info `0x57` equals header `0x53`.
- Model family: a file marked `D6 Series` is accepted by a device reporting `D6`, `D6 Pro` or `D6 Series`; otherwise the two strings must be equal.

### The D6 family cannot be told apart

In November 2026 the current firmware files for D6 (1.0.51), D6 Pro (1.0.53), D6+ (1.0.20) and D6 Ultra (1.0.1) all carried the same manufacturer, the family string `D6 Series` and hardware version 1.0.1. None of the checks above can distinguish them, so nothing in the protocol prevents flashing one model's firmware onto another. What the charger does with a wrong-model image is **unknown**.

## Other HOTA chargers

Firmware files for other families use the same header layout with a different family string (`H6 Series`, `F6 Series`, `S6 Series`, `T6 Series`). **Observed** in the files only; nothing in this document has been tested on those chargers.
