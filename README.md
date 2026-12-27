# SE-10 for the Macintosh SE

**Classic PiStorm Rev B · MAX II EPM240T100C5 · Direct 68000 socket · 129.6 MHz PI_CLK**

[Download SE-10](https://github.com/Frimples/PiStorm-MacSE-SE07/releases/tag/se10) · [Programming and recovery](docs/install.md) · [Host interface](docs/protocol.md) · [Build and validation](docs/validation.md) · [Previous SE-07 release](https://github.com/Frimples/PiStorm-MacSE-SE07/releases/tag/se07)

SE-10 is experimental CPLD firmware for the Classic PiStorm on a Macintosh SE logic board. The repository retains its original SE07 name. This release includes the Verilog, Quartus project, tests and programming image. The Raspberry Pi kernel, Macintosh software and ROM are separate.

**Check host support before programming.** Use a host that supplies 129.6 MHz on GPIO4, implements the SE reset and status protocol and coordinates access to the bus from one owner. Keep a working programmer, your previous CPLD image and the corresponding Pi setup available. Never use this image on a different pinout or CPLD.

## What changed since SE-07

- The socket cycle, peripheral timing and completion logic use separate state and clock enables. The host clock stays at 129.6 MHz.
- SE-09 introduced a tagged sequence for writing screen words. After the first full address, an eligible continuation reuses the high address. The host still selects each word and the motherboard still controls when RAM can respond.
- SE-10 adds tagged, fixed-address transfers for the NCR5380 SCSI controller. A supporting host can move successive bytes without resending the whole address. GPIO1 toggles on successful transfers while a stream owns it. The host must end the stream before using GPIO1 for interrupt status again.
- Ordinary transfers retain the SE-07 interface. A host must explicitly probe and select the newer paths. The SE-10 image alone cannot accelerate SCSI commands, change disk verification policy or set the Pi clock.

The development SE reached Finder with SE-10 and a compatible Pi 4 host and ran Speedometer on SCSI storage. Performance depends on host scheduling, device response and verification policy. No minimum transfer rate is guaranteed. The [SE-07 test record](https://github.com/Frimples/PiStorm-MacSE-SE07/blob/se07/docs/validation.md) covers the older image.

## Comparison with stock PiStorm

For a concrete comparison, **stock** below means the [upstream PiStorm Verilog at 88937a6](https://github.com/captain-amygdala/pistorm/blob/88937a623bb71e849c596c86bece4649d815f8e8/rtl/pistorm.v). Other PiStorm firmware variants can have different behavior.

| Bus operation | Stock PiStorm | SE-10 and the effect on the SE |
|---|---|---|
| Socket clock | Selects the CPU clock or a clock derived from C1/C3. | Always samples the SE's C8M input. A clock-select setting cannot switch the state machine to the C1/C3 path. |
| Address setup | Enables the address, drives R/W and asserts /AS in S2. | Presents address and direction on the preceding synchronized falling edge. The BBU sees setup time before /AS starts the request. |
| Read capture | Opens the latches in S4 on both reads and writes, then closes them on entry to S5. | Opens them only for reads and normally closes at S5 exit. This leaves more time for RAM data to settle after /DTACK. |
| VIA transfers | Ends /VMA in S6 and releases address and data in S7. | Keeps /VMA, address and write data through the E falling edge. This protects the end of a VIA write. |
| Pi handoff | BUSY can fall during S4, before socket cleanup. | Holds BUSY through socket cleanup for ordinary requests. The Pi can wait for a single completion boundary before changing the latches. |
| Bus errors | No /BERR exit in the wait state. The lower status bits read as zero. | Reports failed cycles, write faults and external reset. A failed read leaves the old latch disconnected and returns `0xFFFF`. |
| Reset and launch | A high-address write requests a cycle. | Starts with reset asserted. An accepted low-address write must precede launch. Reset can cancel a pending request before its strobes. |
| ROM diagnosis | One capture point. | Mode B delays capture by three PI_CLK ticks only for word reads at `0x400000-0x40FFFF`. Mode A is the normal setting. |

The four Pi registers, 16-bit data path, byte lanes, interrupt-level sampling and basic /DTACK and /VPA handshakes are inherited from PiStorm. The SE still controls RAM and CRT access. SE-10 leaves the BBU in place and waits for the board to acknowledge the transfer. It adds no video engine, sound mixer or disk driver.

## Before you use it

- Match the Rev B pinout, EPM240 device and SE direct-socket wiring. Other CPLDs, other Macintosh models and multi-master configurations are outside this release.
- Verify the [host requirements](docs/protocol.md). The clock frequency is a requirement on the Pi. It is independent of the Macintosh CPU socket clock.
- On a development machine, run `make verify` to check the image or `make test` to run the self-contained simulations. Neither command accesses hardware.
- Follow the [programming guide](docs/install.md) only with a tested way back. Changing the Pi's boot files alone cannot restore overwritten CPLD logic.

## Source and credits

[rtl/pistorm.v](rtl/pistorm.v) is the complete synthesizable design. SE-10 builds on the [PiStorm project](https://github.com/captain-amygdala/pistorm/tree/88937a623bb71e849c596c86bece4649d815f8e8) through the earlier SE socket work. Credit to Claude Schwarz, Niklas Ekstr&ouml;m and the PiStorm developers. See the [MIT license](LICENSE) and the original notices in the project and Altera-generated programming files. The optional BBU simulation model is supplied separately by the tester.
