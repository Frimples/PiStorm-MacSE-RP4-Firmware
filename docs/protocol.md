# Integrating the SE-10 socket interface

[Return to overview](../README.md) | [Read the Verilog](../rtl/pistorm.v) | [Changes since SE-07](se07-to-se10.diff)

## Clocks and wiring

The Pi supplies PI_CLK at 129.6 MHz on GPIO4. With a verified 648 MHz source the integer divider is five. Check the actual parent frequency before selecting a divider. The SVF cannot configure the Pi. The legacy RTL name `c200m` denotes PI_CLK regardless of rate.

The SE supplies C8M on M68K_CLK. Three registers sample the socket clock into PI_CLK. The state machine detects transitions between the last two stages. The E counter advances on detected falling edges, with six socket periods low and four high. Stock also divides by ten, but uses a separate clocked process on the selected bus clock. C1, C3 and CLK_SEL have no timing role in SE-10.

| Pi GPIO | Signal | Direction at Pi |
|---|---|---|
| 0 | PI_TXN_IN_PROGRESS (BUSY) | Input |
| 1 | PI_IPL_ZERO or stream completion | Input |
| 2-3 | PI_A[1:0], bit 0 on GPIO2 | Output |
| 4 | PI_CLK | Output |
| 5 | PI_RESET | Input |
| 6, 7 | PI_RD, PI_WR | Outputs, active high |
| 8-23 | PI_D[15:0], bit 0 on GPIO8 | Bidirectional |

Use a single bus owner. The function codes stay at zero, /BG stays inactive and there is no /BR or /BGACK arbitration. The BBU's internal scheduling of video and RAM is a different mechanism.

## Host sequence

1. Establish the clock and idle control levels. At power-up STATUS is zero and the CPLD holds /RESET and /HALT low. Check for the status signature before releasing the board. Write `0x0002` to release both lines in mode A. Allow reset synchronization and check the board has actually left reset.
2. Wait for BUSY low with a deadline. Check status and service outstanding faults. For a write, stage the data in register 0 before issuing the address.
3. Write register 1 with A15..A0. This sets BUSY when accepted. Write register 2 with A23..A16 in bits 7..0, **byte** in bit 8 and **read** in bit 9. Zero bits 15..10. A word read at `0x400000` uses LO `0x0000` and HI `0x0240`. Use aligned addresses for words. Even bytes use /UDS and the upper lane, odd bytes /LDS and the lower lane.
4. Return the Pi data pins to input before reading. Confirm the request was accepted and wait for completion with a deadline. Read register 3 and handle flags before consuming register 0 on a successful read. Consume data before another transfer.
5. On timeout stop issuing transactions and capture status, pins, direction, address and operation. A target that supplies neither acknowledgement nor /BERR can stall the machine indefinitely. There is no autonomous timeout. Recover under host control and verify idle before any further access. A write may already have affected a peripheral.

PI_RD and PI_WR are sampled through two stages. Keep select and data stable through the sampled edge and provide low time between pulses. Allow the registered status response to settle. Never drive both strobes or change address latches during a live transaction. The LO/HI check is a sequencing guard, not a hardware queue. Latch controls respond directly to the Pi strobes even when launch is inhibited.

## Optional host operations

The host owns all latches and GPIO direction changes. First confirm ordinary mode A with no fault. At idle, write STATUS `0x5502` for the SE-09 page probe or `0x6702` for SE-10 streaming. Inspect status bits 12..5 for `0xBE` or `0xBF` respectively. Each probe replaces the control word, releases reset and selects A. Return to ordinary mode with STATUS `0x0002`. Check fault flags separately. Use ordinary transactions if a capability is absent.

**Screen writes.** A full aligned write with HI `0xA43F` or `0xA47F` can prime a page. While the page is valid an even LO with `0x2700 <= (LO & 0x7FFF) < 0x7C80` can be followed by DATA to launch another word. Wait for completion before the next LO. STATUS terminates the page sequence. The host is responsible for the correct RAM mapping and bounds.

**NCR5380 transfers.** Configure the controller and verify phase, direction and readiness before starting. Each tagged launch performs the first byte. The address stays fixed for the burst.

| Direction | Address | LO | HI | Continuation |
|---|---|---|---|---|
| Read | `0x5FF260` | `0xF260` | `0xB35F` | After each completion, read register 1 to take the current byte and launch the next on release of RD. Read register 0 for the final byte to avoid overreading. |
| Write | `0x5FF201` | `0xF201` | `0xB15F` | Stage the first byte on both lanes via DATA before LO and HI. Each subsequent DATA write launches one byte. |

GPIO1 is a completion toggle throughout the tagged burst, including the interval after the final byte. Wait for BUSY low and the expected toggle, first 1 then 0 and so on. Observe a bounded deadline and reset state. A failed transfer must never be assumed complete. After a successful burst write STATUS `0x0002` before unrelated writes, verify ordinary signature and flags, then resume IPL sampling. On timeout or reset stop transfers and diagnose before recovery. Never blindly replay a write. The CPLD does not implement command scheduling, media sync or verification.

## STATUS is asymmetric

Read with `(value & 0x1ff0) == 0x17a0` for A or `0x17b0` for B. A clean result also requires `(value & 0x000f) == 0`. GPIO5 alone cannot establish readiness. The RTL drives PI_RESET high both during host-requested reset and when the synchronized external reset line is released.

| Read bits | Meaning | Lifetime |
|---|---|---|
| 15..13 | Inverted socket IPL | Updated after two matching samples |
| 12..5 | Ordinary signature `0xBD` | Probe and stream exceptions below |
| 4 | ROM capture mode | Echo of last STATUS write |
| 3 | External reset observed after release | Sticky |
| 2 | Fault while R/W indicated write | Sticky |
| 1 | Failed transaction | Cleared at next accepted LO |
| 0 | Fault pending | Sticky |

A STATUS write replaces the control word. Bit 1 releases reset, bit 4 selects B and bit 0 acknowledges sticky flags. Write `0x0003` for acknowledge plus release in A, or `0x0013` in B. Preserve the intended mode and reset state explicitly. Writing just `1` asserts reset. Acknowledging does not clear bit 1 of the read result. Fault detection takes precedence over acknowledgement.

A synchronized /BERR while armed or reset during BUSY sets the fault state. The failed data path returns `0xFFFF` with the external read latch disabled. That word is also legal data, so always check status. No failed write is replayed automatically.

## One transfer at the socket

| State | Event | What stays valid |
|---|---|---|
| S0, S1 | After HI, a detected falling edge enables the address and sets R/W. The armed rising phase asserts /AS with an overlapping hold term. | Address and direction precede /AS. |
| S1, S2 | Read lanes assert on rising detection. Write data is enabled before write lanes assert on falling detection. | Only the selected lanes participate. |
| S3 | Wait for /DTACK, a peripheral handshake or fault. With /VPA active, /VMA can assert at E count 2 and complete at count 8. | /AS stays asserted across waits. |
| S4, S5 | Read latches open in S4. A closes on the detected S5 rising exit. | Data has the extra S5 window to settle. |
| S6, S7 | Disarm on falling detection, drop /AS and release byte strobes. Release /VMA, address and write data on the following detected rise. | BUSY falls with final cleanup. |

Mode B is sampled on HI. Only `PI_D[9:0] == 10'h240` qualifies, so byte reads, writes and addresses outside the first 64 KiB at `0x400000` keep their normal timing. Closing both read latches three PI_CLK periods later adds about 23.15 ns to that window. The /DTACK decision and cycle length stay the same. The [physical comparison](validation.md) explains why A remains the default.
