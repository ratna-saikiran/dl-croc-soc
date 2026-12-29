# Fixes from the verification findings, 24 December 2026

Both patches are already applied to the source in this repository, and the full chip rebuild now being routed (run full9) includes them. The advice below was written before that rebuild.

| Patch | Changes the chip? | What it does | Advice |
|---|---|---|---|
| `0001-npu-firmware-fault-handler.patch` | No, software only | The NPU start-up code now installs a fault handler; adds the test `test_npu_fault` | Apply now |
| `0002-uart-sync-before-loopback.patch` | Yes, 2 UART files | The receive pin goes straight into its synchroniser; adds the test `test_uart_loopback` | Put it in if the chip is rebuilt for another reason; not worth a new run by itself |

Apply from the source root: `patch -p1 < 0001-npu-firmware-fault-handler.patch`. The patches are independent of each other.

## NPU faults: the earlier finding was wrong

I reported that an NPU fault is invisible to the CPU because `io_fault` is not connected. It is visible: `io_fault` also sets bit 1 of the NPU status register, and the NPU halts with it, which raises the interrupt. `test_npu_fault` shows this on the original RTL, so **the chip needs no change**.

The real problem was in the software. A bad instruction or address makes the NPU jump to its trap address, which is 0 after reset. That is also the program start, so the NPU silently starts again and never halts. The new start-up code sets a trap handler. It writes the cause, the program address and the bad address to 0x101F10, 0x101F14 and 0x101F18, then stops the NPU with status 3.

NPU programs with their own start-up file need the same lines. That includes `mnist_sim/npu/crt.S`, which has not been changed.

## UART

The loopback multiplexer sat between the pin and the synchroniser. With loopback off, the old and new UART are proven to behave identically in every cycle (1,138 of 1,138 points). The clock-crossing finding on the pin is gone.

The UART ignores a divisor of 1. The fastest setting is 2, which is 625 kbaud at 20 MHz.

## NPU bridge: no bug found, much stronger checks

No RTL change. The proof has new rules: every transfer happens exactly once, keeps its id, and never gets stuck. A new check, `verif/run bridge`, sends random bursts, stalls and errors through the bridge.

- Planted bugs: 69 of 80 are caught. I read the other 11: each changes only values that nothing uses, so the bridge behaves the same.
- Line coverage of our own RTL: 70.2% before, 98.2% now. About 13 points of that come from the bridge test alone, because this NPU never sends bursts. The 2 lines left are fallback branches that the proof shows can never run.

## Checks on the design with both patches

See `results/signoff_audit.txt`. No check fails. The layout checks in it are for the UART block, laid out again with the new RTL, not for the chip. The warnings are the known ones: lint style, 8 JTAG crossings awaiting review, 2 latches in the NPU clock gate, no scan chains, slew limits and metal density on the small block, and one known NPU assertion during random power-up.

The checks were run by script, following the agents' instructions. The agents themselves were not run live, because Claude Code is not signed in on the cloud machine.
