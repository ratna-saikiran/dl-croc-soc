# Verification agents, RTL to GDS

22 Claude Code agents for the Croc + Coral NPU SoC on Sky130: one lead and 21 specialists. Each specialist runs real check scripts (`verif/run <check>`), reads the evidence and reports. No agent edits the design by itself, except that `coverage-closer` and `formal-prover` may write new tests and properties.

## Install

From the root of the SoC source (the folder with `rtl/`, `sw/` and `sky130/`):

    # verif/ and .claude/agents/ are already in this repository
    tar xzf verif/uart_reference_run.tar.gz      # optional: the finished UART layout, so every check works today
    verif/run --list

It adds `.claude/agents/` and `verif/`. The first simulation also creates its build folder in `verilator/`. The checks run in the Docker image `hpretl/iic-osic-tools:2026.09`, or directly if you are already inside it. Agents appear after Claude Code is restarted in that folder.

**While the chip is routing on the Mac mini, do not run checks there.** `verif/run` refuses to start when another container of the same image is running. `place-route-doctor` can still read the run's files directly.

## Use

    claude --agent tapeout-lead          then: "verify everything" or "are we ready to tape out?"

Or, in a normal session: "use the timing-signoff agent on run full4".

Without agents: `verif/run <check>`, `verif/run --summary`, `verif/run signoff`.
For a layout run: `RUN=sky130/ll_chip/runs/<tag> verif/run drc`.

## The agents

| Stage | Agent | Check | What it answers | Proven on |
|---|---|---|---|---|
| All | `tapeout-lead` | runs the others | Are we ready for the next stage? | see note 1 |
| RTL | `rtl-lint` | `lint` | Is the code clean? | whole SoC |
| RTL | `rtl-sim` | `sim`, `bridge` | Do all programs run? Does the NPU bridge survive random traffic? | whole SoC, NPU bridge |
| RTL | `powerup-xprop` | `xprop` | Does it start from any power-up state? | whole SoC |
| RTL | `coverage-closer` | `coverage` | What was never exercised? | whole SoC |
| RTL | `cdc-rdc` | `cdc` | Are clock and reset crossings safe? | whole SoC |
| RTL | `formal-prover` | `formal` | Does the NPU bridge hold for every input? | NPU bridge |
| RTL | `testbench-auditor` | `mutation`, `selftest` | Would the checks notice a bug? | bridge, UART block |
| Synthesis | `synthesis-verifier` | `synth`, `cellmodels` | Is the netlist sound? | whole SoC |
| Synthesis | `equivalence-checker` | `lec` | Is the netlist still the RTL? | UART block |
| Synthesis | `constraints-checker` | `sdc` | Is every path constrained? | whole SoC |
| Synthesis | `dft-checker` | `dft` | Can a faulty chip be found by test? | UART block |
| Gates | `gate-sim` | `gls`, `gls_soc` | Do the gates run the software? With real delays? | whole SoC without delays, UART block with delays |
| Layout | `place-route-doctor` | `route` | Why does routing not converge? | UART block |
| Layout | `timing-signoff` | `sta` | Setup, hold, slew, load at 9 corners | UART block |
| Layout | `power-integrity` | `power` | Power, voltage drop, electromigration | UART block |
| Physical | `drc-signoff` | `drc` | Can it be manufactured? | UART block, base Croc chip (KLayout only, 14 min) |
| Physical | `lvs-signoff` | `lvs` | Is the layout the circuit? | UART block |
| Physical | `antenna-checker` | `antenna` | Will gate oxides survive manufacture? | UART block |
| Physical | `erc-checker` | `erc` | Floating gates, leaks, wrong wells | UART block |
| Physical | `density-fill` | `density` | Is metal density inside the limits? | UART block, base Croc chip |
| Release | `gds-release` | `gds`, `signoff` | Is this the right file, and did every check run on it? | UART block |

1. The scripts were run and tested. The agent files were checked for valid format, but have not yet been run inside a Claude Code session.
2. "UART block" is Croc's own UART, taken from RTL to GDS with LibreLane for this purpose. It is small, so the whole chain runs in minutes. A finished layout of the full chip does not exist yet.

## Results

PASS, WARN (a person must accept it), FAIL, BLOCKED (an input is missing). Every check writes `verif/out/<check>/result.json` with its evidence next to it. The exit code is 0, 0, 1 and 3.

`verif/run signoff` lists every check and fails if one is missing, failing, older than the design, or made for another design.

Only a person edits `cdc_allow.txt`, `xprop_known.txt` and `sim_skip.txt`.

## Not covered

- Pad ring, ESD and package: no pad ring is in this design yet.
- Inside the SRAM macros: they are third-party and their timing models exist for the typical corner only.
- Setup and hold inside gate-level simulation: Icarus ignores those checks, so static timing covers them.
- Dynamic voltage drop, signal crosstalk and transistor aging: no usable open tool is in the image.
- CPU instruction-set compliance: CVE2 and the Coral core are verified by their own projects. A comparison with Spike would be the next check to add.
- FPGA prototype: handled in the ZCU102 work.
