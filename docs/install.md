# Programming and recovery

[Overview](../README.md) | [Host requirements](protocol.md) | [Release files](https://github.com/Frimples/PiStorm-MacSE-SE07/releases/tag/se10)

## Decide whether to program

SE-10 changes nonvolatile logic on the PiStorm. Use this release on a **Classic PiStorm Rev B with an Altera MAX II EPM240T100C5** wired to the Macintosh SE 68000 socket. Check the PCB, part marking and pin assignments against [pistorm.qsf](../rtl/pistorm.qsf). The JTAG identifier confirms the device family only. Do not substitute a 570, MAX V, PiStorm32 or another board layout.

Have all three items ready before writing anything.

1. A tested programming environment that can run independently of the Mac boot process.
2. Your exact previous CPLD image, its checksum and the Pi configuration and software that work with it. Verify that you can access the recovery files from the programming environment.
3. Pi software implementing the [SE-10 interface](protocol.md) at 129.6 MHz. The development setup used a Raspberry Pi 4. A PiStorm host that expects stock status bits or uses a faster PI_CLK is unsuitable.

If any of these are missing, use the [offline tests](validation.md) and defer programming. No Macintosh ROM or ready-to-boot Pi image is distributed here.

## Verify the image offline

Use the image and helper from the SE-10 release together, or use the repository's `firmware/` directory. From that directory run the following on Linux.

```sh
if test -f SHA256SUMS; then sha256sum -c SHA256SUMS; fi
bash se10.sh --verify
```

| Field | SE-10 value |
|---|---|
| File | `se10-129.6MHz.svf` |
| SHA-256 | `fa270744c091e453ca92c5b47d91b3c2d0361a6486c5e5ad47925f3d836e8f04` |
| JTAG ID expected by the helper | `0x020a10dd` |
| Quartus USERCODE in SVF | `00172CA0` |
| Quartus CHECKSUM in SVF | `00173190` |

The offline check verifies the file contents only. USERCODE and CHECKSUM are image metadata, distinct from the running GPIO status signature.

## Identify the device first

The helper expects the [PiStorm Firmware programmer](https://github.com/LemaruX/PiStorm-Firmware) and its `pistormflash` command. See the [reference detection and programming script](https://github.com/Frimples/PiStorm-Firmware/blob/30ca9f10d420afbc4189d62c46674e16401e98bd/flash_original.sh) for the interface. The programmer itself is an external dependency.

Use a separate Pi OS programming environment. Stop the emulator and any software driving these GPIO lines. The helper checks for a process named `emulator` only. Run as an ordinary user. In the example the two repositories are siblings in your home directory. Adjust the paths for your setup.

```sh
SE10="$HOME/PiStorm-MacSE-SE07/firmware"
cd "$HOME/PiStorm-Firmware"
bash "$SE10/se10.sh" --check
```

Expect one device reporting `idcode=0x020a10dd`. Stop on a mismatch, multiple devices or a programmer error. This command queries JTAG without writing the image.

## Program only after all checks pass

From the same directory, with stable power, issue the explicit programming command.

```sh
bash "$SE10/se10.sh" --program
```

The helper repeats the checks and requires you to type `PROGRAM-SE10`. This overwrites the CPLD. Wait for successful completion. If the writer fails, stay in the programming environment and recover before attempting to boot the Mac.

Power off before changing cards. With the matching host, check PI_CLK and the mode A signature `(status & 0x1ff0) == 0x17a0`. After reset release, confirm BUSY is low and the status low nibble is clear. Start with bounded read checks. Stop on unexpected flags, inconsistent data or missing acknowledgement.

## Roll back

If your last working setup was SE-07, the original [SE-07 release](https://github.com/Frimples/PiStorm-MacSE-SE07/releases/tag/se07) and its [installation guide](https://github.com/Frimples/PiStorm-MacSE-SE07/blob/se07/docs/install.md) remain available. The repository also includes the original SE-07 helper and SVF. Restore the Pi software used with that image and disable SE-10 streaming on the older firmware.


Return to the independent programming environment, stop all bus users, recheck the device and verify your saved image's checksum. Use the original programmer and procedure for that exact image. If it was a compatible SVF programmed with `pistormflash`, run `./pistormflash -s "$PREVIOUS_SVF"` from the programmer directory with `PREVIOUS_SVF` set to the verified full path. The SE-10 helper deliberately accepts only the SE-10 file.

Confirm programming succeeded, power off, restore the matching Pi software and configuration, then repeat your previous baseline checks. A generic file labelled "original" may differ from your previous build.
