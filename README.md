# HOTA Updater for Mac

An unofficial, free and open-source macOS app that updates the firmware of HOTA D6-series battery chargers. The official updater (HTLoader) only runs on Windows; this app does the same job natively on a Mac, with no driver and no virtual machine.

[Leia em português](README.pt-BR.md)

> **Unofficial project.** Not affiliated with, endorsed by, or supported by Shenzhen HOTA Technology. "HOTA" is their trademark and is used here only to say which chargers the app works with. Flashing firmware always carries some risk. You use this app at your own risk; see [Disclaimer](#disclaimer).

## Status

| Charger | Firmware download | Tested on real hardware |
|---|---|---|
| D6 Pro | yes | **Yes**: one unit, updated 1.0.52 → 1.0.53 |
| D6 | yes | No |
| D6+ | yes | No |
| D6 Ultra | yes | No |

All four models speak the same update protocol and their firmware files have identical headers, so the app is expected to work on all of them, but only the D6 Pro has actually been flashed with it. If you try another model, please open an issue and report the result, success or failure.

Chargers sold under other brands that are reported to share this hardware (for example Hobbymate) have not been tested.

## What it does

- Detects the charger when you plug in the USB cable and shows the installed firmware version.
- Downloads the latest firmware for the model you choose, directly from HOTA's official support page.
- Checks the firmware file's two CRC checksums before allowing a flash.
- Flashes with a progress bar: erase, write, verify, reboot.
- Also accepts a `.prg` file you already have (for example, to go back to an older version).

## What it does not do

- It does not include or redistribute any HOTA firmware or software. Firmware is fetched from HOTA's site at the moment you ask for it.
- It does not modify, unlock or patch firmware. It sends the official file to the charger unchanged.
- It collects nothing. The only network requests go to `hota-exp.com`, to find and download the firmware. The only thing stored on your Mac is the charger model you picked.

## Read this before flashing

1. **Pick the exact model of your charger.** The charger only reports its family ("D6 Series"), not the exact model, and the firmware files for D6, D6 Pro, D6+ and D6 Ultra cannot be told apart by their headers. Neither this app nor the official tool can stop you from sending, say, D6 Pro firmware to a plain D6. Your choice in the model menu is the only protection, and nobody here knows what a wrong-model flash does to a charger.
2. **Do not unplug USB or power while it is writing.** It takes about a minute.
3. **Disconnect all batteries** from the charger before you start.
4. If the app warns that the file is *older* than the installed version, stop and double-check the model. That warning usually means the wrong model is selected.

If a flash is interrupted, the charger's bootloader lives in a separate memory region and should still start, so entering update mode again and repeating the flash is expected to work. This recovery path has not been tested.

## Requirements

- macOS 13 (Ventura) or newer
- A micro-USB **data** cable (charge-only cables will not work)
- Xcode or the Xcode Command Line Tools, to build the app

There is no prebuilt download yet. For now you build it yourself, which takes one command.

## Build

```bash
git clone https://github.com/fpvnicolas-byte/hota-updater-for-mac.git
cd hota-updater-for-mac
./build_app.sh
open "dist/HOTA Updater.app"
```

The script produces `dist/HOTA Updater.app` and `dist/HOTA-Updater.dmg`.

- With the full Xcode selected, the build is universal (Apple Silicon and Intel). With only the Command Line Tools, it is built for your Mac's processor only. The script tells you which one you got.
- An app you build yourself opens normally on your own Mac. If you send the DMG to someone else, macOS will block it on first launch unless it is signed with an Apple Developer ID and notarized. `SIGN_ID="Developer ID Application: Your Name (TEAMID)" ./build_app.sh` signs it, and the script then prints the notarization commands.

## How to update your charger

1. Open **HOTA Updater** and choose your charger model. The app downloads the latest firmware for it.
2. Power the charger normally and connect the micro-USB port on its side to your Mac. The app shows the installed version and tells you whether a newer one exists.
3. If there is a newer version, put the charger in update mode:
   1. Unplug the charger from power. Leave the USB cable connected and the app open.
   2. Hold the **CH** button and plug the power back in.
   3. The screen stays off in update mode. That is normal.
4. The app now shows an **Update** button. Click it, confirm, and wait for it to finish.
5. The charger restarts by itself and the app shows the new version.

The order matters: USB connected and app open *before* powering on with CH held. The bootloader only stays active if a computer talks to it right after power-on; otherwise the charger continues to its normal menu.

## Known limitations

- **Only one charger has been tested** (see Status).
- **Mode detection is based on that one charger.** The app decides whether it is talking to the bootloader or to the running firmware from the version numbers in the reply. The rule matches the tested D6 Pro; it may be wrong on other models or bootloader versions. If the app shows a nonsensical installed version (such as 0.0.4), do not flash, and please open an issue with the "Resposta bruta" (raw reply) line from the log.
- The interface is in Portuguese only.
- It matches the charger by USB ID `0483:5750`, which is a generic STMicroelectronics ID. Another device with the same ID may be detected, but the app only enables flashing after a valid reply naming a matching manufacturer and family.

## How it works

The charger's bootloader is a plain USB HID device, which macOS can talk to without a driver. The update protocol was worked out by studying how the official Windows tool communicates with the charger, for the purpose of interoperability. It is documented in [docs/PROTOCOL.md](docs/PROTOCOL.md) so that others can port it to Linux or to other HOTA models.

## Contributing

Reports from other chargers are the most useful contribution. Please include the charger model, the versions the app showed, the full log text, and what happened. Pull requests are welcome.

## Disclaimer

This software is provided "as is", without warranty of any kind, as stated in the [MIT License](LICENSE). The authors are not responsible for damaged chargers, batteries or anything else. Updating firmware with an unofficial tool may affect your warranty. If you are not comfortable with that, use the official HTLoader on Windows.

HOTA and the names of its products are trademarks of their respective owner. This project is independent and has no connection to them.
