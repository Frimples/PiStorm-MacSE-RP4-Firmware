# SE-07 for the Macintosh SE

**Classic PiStorm Rev B · MAX II EPM240T100C5 · Direct 68000 socket · 129.6 MHz PI_CLK**

SE-07 is experimental CPLD firmware for a Classic PiStorm installed in a Macintosh SE. It changes the order of events on the 68000 socket so the SE can see a stable address before a request, supply data during the read window and finish a peripheral cycle before the Pi reuses the bus.

[Download SE-07](https://github.com/Frimples/PiStorm-MacSE-SE07/releases/tag/se07) · [Programming and recovery](docs/install.md) · [Host protocol](docs/protocol.md) · [Build and evidence](docs/validation.md) · [RTL changes](docs/stock-to-se07.diff)

> **Check the Pi software first.** This image requires a host that supplies **129.6 MHz on GPIO4** and understands the SE-07 reset, BUSY and status protocol. The SVF programs the PiStorm CPLD. The Pi kernel, boot media, ROM and Macintosh software are separate. Keep your previous CPLD image and matching Pi software together for recovery.

## What changes on the SE

The SE's BBU (Bob Bailey Unit) coordinates memory access with video fetches. A bus acknowledgement tells the processor when it may advance. The external data latches still have to capture the right word. The VIA, which handles several of the SE's slower peripherals, also needs signals held around its E clock. SE-07 addresses both timing problems in the socket interface.

For a concrete comparison, **stock** below means the [upstream PiStorm Verilog at 88937a6](https://github.com/captain-amygdala/pistorm/blob/88937a623bb71e849c596c86bece4649d815f8e8/rtl/pistorm.v). Other PiStorm firmware variants can have different behavior.

| Bus operation | Stock PiStorm | SE-07 and the effect on the SE |
|---|---|---|
| Socket clock | Selects the CPU clock or a clock derived from C1/C3. | Always samples the SE's C8M input. A clock-select setting cannot switch the state machine to the C1/C3 path. |
| Address setup | Enables the address, drives R/W and asserts /AS in S2. | Presents address and direction on the preceding synchronized falling edge. The BBU sees setup time before /AS starts the request. |
| Read capture | Opens the latches in S4 on both reads and writes, then closes them on entry to S5. | Opens them only for reads and normally closes at S5 exit. This leaves more time for RAM data to settle after /DTACK. |
| VIA transfers | Ends /VMA in S6 and releases address and data in S7. | Keeps /VMA, address and write data through the E falling edge. This protects the end of a VIA write. |
| Pi handoff | BUSY can fall during S4, before socket cleanup. | Holds BUSY through S7 cleanup. The Pi can wait for a single completion boundary before changing the latches. |
| Bus errors | No /BERR exit in the wait state. The lower status bits read as zero. | Reports failed cycles, write faults and external reset. A failed read leaves the old latch disconnected and returns `0xFFFF`. |
| Reset and launch | A high-address write requests a cycle. | Starts with reset asserted. An accepted low-address write must precede launch. Reset can cancel a pending request before its strobes. |
| ROM diagnosis | One capture point. | Mode B delays capture by three PI_CLK ticks only for word reads at `0x400000-0x40FFFF`. Mode A is the normal setting. |

The four Pi registers, 16-bit data path, byte lanes, interrupt-level sampling and basic /DTACK and /VPA handshakes are inherited from PiStorm. The SE still controls RAM and CRT access. SE-07 leaves the BBU in place and waits for the board to acknowledge the transfer. It adds no video engine, sound mixer or disk driver.

## What has been demonstrated

On the development SE, a 32-byte RAM test and a separate sparse address test completed without mismatches. The paired Pi 4 software also reached Finder and ran games including Doom. These are observations from one setup. The [test record](docs/validation.md) includes the failed ROM comparison, successful repeats under different conditions, timing margins and coverage limits.

**Use mode A.** Delaying the ROM capture in mode B did not consistently improve physical reads. There is no claim of universal ROM reliability, faster execution or a measured failure-rate improvement over every stock build.

## Before you use it

- Match the Rev B pinout, EPM240 device and SE direct-socket wiring. Other CPLDs, other Macintosh models and multi-master configurations are outside this release.
- Verify the [host requirements](docs/protocol.md). The clock frequency is a requirement on the Pi. It is independent of the Macintosh CPU socket clock.
- On a development machine, run `make verify` to check the image or `make test` to run the self-contained simulations. Neither command accesses hardware.
- Follow the [programming guide](docs/install.md) only with a tested way back. Changing the Pi's boot files alone cannot restore overwritten CPLD logic.

## Source and credits

[rtl/pistorm.v](rtl/pistorm.v) is the complete synthesizable design. SE-07 builds on the [PiStorm project](https://github.com/captain-amygdala/pistorm/tree/88937a623bb71e849c596c86bece4649d815f8e8) through the earlier SE socket work. Credit to Claude Schwarz, Niklas Ekstr&ouml;m and the PiStorm developers. See the [MIT license](LICENSE) and the original notices in the project and Altera-generated programming files. The optional BBU simulation model is supplied separately by the tester.
