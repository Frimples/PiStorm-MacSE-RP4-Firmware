# Building and evaluating SE-10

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

The recipe uses a fresh directory under `build/`, fits the EPM240T100C5 with seed 2 and compares every non-comment line of the generated SVF against the release. A different design or tool version can produce a different fit and fail that comparison. Preserve the checked-in image for comparison. The release build used 25.1std.0 Build 1129 Lite Edition. The release check compares all programming commands and ignores SVF comment lines.

**Use the Makefile for synthesis.** The inherited [SDC file](../rtl/pistorm.sdc) is a template with a 5 ns clock and legacy project metadata. [clock_plan.py](../clock_plan.py) generates 7.716 ns constraints and adds 0.100 ns setup uncertainty. Placement uses 40% duty. [corners.tcl](../corners.tcl) checks the same placement at 40%, 50% and 60%. [io.tcl](../io.tcl) extracts pin delays. The SVF programmer's 100 kHz JTAG setting is separate from PI_CLK.

## Optional motherboard simulations

The external BBU model is a simulation input only. The CPLD contains just [pistorm.v](../rtl/pistorm.v). For these extra checks supply your own authorized copy of `BBU.v` from `bbu343s0107_2026-12-10-3.zip` in `model/BBU.v`. The model is excluded from this repository. The expected SHA-256 is `4d36b999853006299e907a1c3a9767ea9a5fb906bd5e4b5a43c6b77ac3d59658`.

```sh
mkdir -p model
# Place BBU.v in model/ before continuing
make model-check
make stream
make -j3 extended
make timeout DUTY=40
make timeout DUTY=60
make -j3 firmware
```

`firmware` repeats the extended suite, rebuilds and checks fitted delays. The long timeout runs are separate. Neither target programs a device. The [fixture](../bbu_tb.v) uses a simplified RAM model and synthetic data. It does not include Apple ROM contents. The [window test](../window_tb.v) deliberately changes a synthetic bit between capture points, demonstrating that A and B can discriminate a late transition.

## SE-10 validation

The published image targets EPM240T100C5, uses 154 of 240 logic elements and 59 of 80 pins, and was rebuilt at 129.6 MHz with seed 2. The rebuilt SVF matched the programming commands in the tested image. The SE-07 image and helper are unchanged.

| Check | Result |
|---|---|
| Slow model at 40%, 50% and 60% duty | Setup +0.361 ns, hold +1.375 ns |
| Fast model at the same duties | Setup +5.071 ns, hold +0.300 ns |
| Fitted socket and BBU timing | 96 passed, 0 failed |
| Fitted U3 checks | 48 passed |
| Stream regression | Passed at all three starting phases, including delayed DRQ, final-byte handling, reset, bus error and recovery |

Run `make rebuild QUALIFY=1` with the BBU model and Quartus installed for the fitted U3 and timing tests. The timing numbers describe the fitted CPLD and modeled delays. They do not include every board, cable, drive or host scheduling variation.

## Source history

The [stock to SE-07 diff](stock-to-se07.diff) applies to the [pinned upstream source](https://github.com/captain-amygdala/pistorm/blob/88937a623bb71e849c596c86bece4649d815f8e8/rtl/pistorm.v). The [SE-07 to SE-10 diff](se07-to-se10.diff) continues from that baseline. The release RTL SHA-256 is `c2133871868269bc7662e075537a6a7789a02bd839acb4a73c3a10a05927bb7d`.
