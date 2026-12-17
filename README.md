# UCIe-inspired flit-link verification lab

An original teaching example for **functional verification of a die-to-die data path**. Two endpoints exchange 64-bit flits (fixed-width data units) in both directions, with independent ready/valid flow control. The RTL is deliberately small enough to inspect alongside the waveforms and testbench.

This is **not UCIe IP or a UCIe compliance test**. Ready/valid here is a teaching interface, not FDI or RDI. No PHY, link training, sideband, CRC/retry, or clock-domain crossing is modeled.

```text
A TX  --> [A→B elastic slot] --> B RX
A RX  <-- [B→A elastic slot] <-- B TX
```

A flit transfers on a rising edge only when valid and ready are both high. A stalled output holds its flit stable. A full slot can be drained and refilled in one cycle. Reset discards pending data in both directions.

### Optional registered-ready mode

Set `REGISTER_READY=1` on `flit_link` to use a two-entry buffer in each direction. Upstream ready depends only on registered local occupancy and reset, not downstream ready. This breaks the combinational backward path while preserving one flit per cycle once traffic is flowing. If both entries are full, the first drain frees space on the clock edge; the next cycle is the first opportunity to accept another upstream flit. The default retains the original one-slot behavior and same-edge full drain/refill.

The simulation runner exercises both modes with the same three seeds and checks that toggling downstream ready while the two slots are full cannot change upstream ready before a clock edge. The optional mutation runner restores that forbidden path to show the directed test detects it. The bounded SAT harness still verifies only the default mode. This demonstrates a logical ready-path change, not physical timing closure.

## Run locally

Install Icarus Verilog (including `vvp`) and Bash. From the repository root:

```sh
bash scripts/test.sh --mutation
```

The simulator runs three deterministic seeds. The testbench tracks accepted flits against delivered flits independently in each direction, checks for unexpected data and stable payloads during stalls, and requires evidence of simultaneous bidirectional traffic, stalls, and drain/refill. A directed check fills both slots before reset and verifies that no pending flit survives. Four extra drain cycles check for late duplicates.

The mutation run compiles a temporary variant that flips one payload bit, then requires the testbench to reject it with a payload mismatch. Seeing a simulator `FATAL` in the mutation run is expected; the script succeeds only if all baseline simulations pass and the mutation is caught.

## Bounded exhaustive verification

Install Yosys and run `bash scripts/prove.sh`. The SAT check starts in reset and checks eight time steps with arbitrary 64-bit data, source valid, receiver ready, and subsequent sampled resets in both directions. A reference scoreboard that does not trust DUT handshakes checks the first pending payload, accepted transfer order, no extra or dropped transfers within the bound, blocked-output stability, simultaneous drain/refill, and reset gating/flush. The checker also requires counterexamples for three temporary RTL mutations: payload corruption, blocking simultaneous drain/refill, and asserting valid in reset.

This is a bounded RTL result, not an unbounded liveness proof. The clock is modeled in discrete steps; analog reset timing, metastability, and UCIe compliance are outside scope.

## Local reference results

Icarus Verilog 12.0, 300 accepted and 300 delivered flits **per direction per seed**:

| Seed | Stalled cycles, A→B / B→A | Same-cycle drain/refill, A→B / B→A |
|---:|---:|---:|
| 1 | 99 / 105 | 247 / 237 |
| 27 | 89 / 92 | 248 / 227 |
| 2026 | 100 / 94 | 238 / 234 |

All seeds passed the reset checks. The bit-flip mutation was detected on the first delivered B→A flit. These are logic simulation results, not silicon measurements or proof of standards conformance.

The workflow under `.github/workflows/` runs both entry points on GitHub Actions. All files in this example were created with AI assistance.

Background on the actual interconnect standard is available from the [UCIe Consortium](https://www.uciexpress.org/).


The simulation also asserts and releases reset entirely between rising clock
edges with both slots full. It checks that handshakes are inactive while reset
is asserted and that queued flits do not reappear on release. A separate
mutation removes asynchronous reset sensitivity; the script must reject it
specifically at the short-pulse check. This is a digital simulation of reset
semantics, not a hardware reset-pulse-width or CDC qualification.
