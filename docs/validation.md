# Building and evaluating SE-07

[Overview](../README.md) | [Host protocol](protocol.md) | [Programming](install.md)

## Reproduce the release

Use Linux with Bash, GNU Make, coreutils, diffutils, Python 3 and Icarus Verilog (`iverilog` and `vvp`). For example, on Debian or Ubuntu install `make python3 iverilog diffutils coreutils`. Run the following commands at the repository root.

```sh
make verify
make test
```

`make test` checks the release hash, runs the independent socket testbench across 70 phase and clock combinations, and runs three Python clock-planning tests. The testbench covers byte lanes, reads and writes, peripheral cycles, fault reporting and reset recovery. Sweeping simulation clocks does not qualify other clock rates for deployment.

For a clean rebuild, install Quartus Prime Lite 25.1 with MAX II support. Put `quartus_sh`, `quartus_sta` and `quartus_cpf` on PATH or pass the tool directory as shown.

```sh
make rebuild QUARTUS_BIN=/path/to/quartus/bin
```

The recipe uses a fresh directory under `build/`, fits the EPM240T100C5 with seed 4 and compares every non-comment line of the generated SVF against the release. A different design or tool version can produce a different fit and fail that comparison. Preserve the checked-in image for comparison. The release build used 25.1std.0 Build 1129 Lite Edition. Rebuilding it for publication changed only the device timestamp comment.

**Use the Makefile for synthesis.** The inherited [SDC file](../rtl/pistorm.sdc) is a template with a 5 ns clock and legacy project metadata. [clock_plan.py](../clock_plan.py) generates 7.716 ns constraints and adds 0.100 ns setup uncertainty. Placement uses 40% duty. [corners.tcl](../corners.tcl) checks the same placement at 40%, 50% and 60%. [io.tcl](../io.tcl) extracts pin delays. The SVF programmer's 100 kHz JTAG setting is separate from PI_CLK.

## Optional motherboard simulations

The external BBU model is a simulation input only. The CPLD contains just [pistorm.v](../rtl/pistorm.v). For these extra checks supply your own authorized copy of `BBU.v` from `bbu343s0107_2026-12-10-3.zip` in `model/BBU.v`. The model is excluded from this repository. The expected SHA-256 is `4d36b999853006299e907a1c3a9767ea9a5fb906bd5e4b5a43c6b77ac3d59658`.

```sh
mkdir -p model
# Place BBU.v in model/ before continuing
make model-check
make -j3 extended
make timeout DUTY=40
make timeout DUTY=60
make -j3 firmware
```

`firmware` repeats the extended suite, rebuilds and checks fitted delays. The long timeout runs are separate. Neither target programs a device. The [fixture](../bbu_tb.v) uses a simplified RAM model and synthetic data. It does not include Apple ROM contents. The [window test](../window_tb.v) deliberately changes a synthetic bit between capture points, demonstrating that A and B can discriminate a late transition.

## Results for this image

| Check | Result |
|---|---|
| Self-contained tests | 70 socket cases and 3 clock tests passed |
| BBU matrix | 192 baseline, 24 ideal, 12 burst, 12 reset, 72 stress, 24 jitter, 96 guard, 12 random and 12 peripheral cases passed |
| Capture window | Synthetic late bit resolved to 1 in A and 0 in B |
| Full BBU timeout | Archived runs at 40% and 60% duty reached /BERR and recovered RAM access |
| Quartus fit | 120 of 240 logic elements and 59 of 80 pins |
| Slow corner | Worst setup +0.205 ns and hold +1.383 ns |
| Fast corner | Worst setup +5.121 ns and hold +0.306 ns |
| Fitted delay simulation | 96 of 96 passed, minimum modeled /AS margin 2.491 ns |

The fitted matrix applies clock-to-output delays for eleven signals to three duty cycles, eight phases and four memory configurations. The 30 ns lag and jitter are model inputs. Internal timing slack covers constrained paths. The SDC excludes asynchronous paths and many external pins. These figures cannot establish electrical margin on an individual logic board. The fixture does not perform full post-route SDF simulation.

## Physical SE observations

The following results are from separate development runs on a single SE with a Classic PiStorm and Pi 4. Each used its own host-side test. Do not combine them into a single error rate.

| Test | Observation | Interpretation |
|---|---|---|
| Small RAM region | 38 phases over 32 bytes, 608 writes and 609 reads including preflight. No mismatch. | Demonstrates repeated access in that region. |
| Sparse RAM addresses | 21 word locations over A1-A20, 798 writes and 799 reads. No mismatch. | A21 was not toggled. This leaves most of RAM untested. |
| ROM A/B | 1,024 pairs across eight offsets. A had 288 mismatches and B had 286. In 281 pairs both disagreed with the reference. | Seven A-only and five B-only mismatches give no convincing advantage to B. |
| GPIO9 bias diagnostic | Two runs each completed 2,048 captures and 6,144 samples without mismatch. | Both idle timing and pull programming changed. The cause of the earlier failures is unresolved. |
| Integrated host | Finder ran and Doom played on the paired Pi 4 software. | End-to-end observations depend on the host software and peripherals. |

Each ROM pair involved two separate reads at the same address, with capture order balanced. Three samples were taken per capture. A mismatch means at least one sample differed from the reference. Two heavily represented offsets (`0x1A` and `0x1C`) used documented words rather than an independent dump of that board's ROM. The experiment compares **two SE-07 settings**, both on the same fit. It cannot quantify improvement over the upstream firmware.

## Trace the source

The [unified diff](stock-to-se07.diff) transforms the [pinned upstream RTL](https://github.com/captain-amygdala/pistorm/blob/88937a623bb71e849c596c86bece4649d815f8e8/rtl/pistorm.v) into this version. The upstream project file names an EPM570 by default. This build selects EPM240T100C5 while retaining the Rev B pin locations.

| File | SHA-256 |
|---|---|
| Upstream Verilog | `8d698eb96361b0e16ff460c11e7b93548073891f531bbc5bbf1b9847c7a3285a` |
| SE-07 Verilog | `b533e4a8316eb6276bbbaeabe2a2aa8a9f280ef5b0c8771f5a640aa426a7e6ef` |
| Released SVF | [SHA256SUMS](../firmware/SHA256SUMS) |
