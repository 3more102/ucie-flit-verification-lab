# UCIe-inspired flit-link verification lab

An original teaching example for **functional verification of a die-to-die data path**. Two endpoints exchange 64-bit flits (fixed-width data units) in both directions, with independent ready/valid flow control. The RTL is deliberately small enough to inspect alongside the waveforms and testbench.

This is **not UCIe IP or a UCIe compliance test**. Ready/valid here is a teaching interface, not FDI or RDI. No PHY, link training, sideband, CRC/retry, or clock-domain crossing is modeled.

```text
A TX  --> [A→B elastic slot] --> B RX
A RX  <-- [B→A elastic slot] <-- B TX
```

A flit transfers on a rising edge only when valid and ready are both high. A stalled output holds its flit stable. A full slot can be drained and refilled in one cycle. Reset discards pending data in both directions.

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

## QoS timer replay

`bash scripts/test_qos.sh` uses Icarus Verilog to check an independent
one-entry teaching model. It drains a priming flit at resolution 30, waits
eight empty cycles, and changes the resolution without resetting the core.
A fresh Low flit remains stalled with intact payload until its priority
promotes. The test checks a reset control, equal held/new count, and two
resolution decreases. An equality-only mutation must fail exactly the two
decrease cases; this test runs in CI without network downloads.

The same fixture can be replayed against a caller-supplied copy of the
public [Tenstorrent QoS buffer](https://github.com/tenstorrent/tt-oca-harness-aou/pull/216)
using Verilator. For example, extract the reference revisions from your
own checkout rather than adding external RTL to this repository:

```sh
git -C /path/to/tt-oca-harness-aou show \
  e7237bce131fd5b3f3d9a023cd6d40c0f158c064:RTL/AOU_TX_QOS_BUFFER.sv > /tmp/qos_fixed.sv
bash scripts/test_qos.sh --aou-rtl /tmp/qos_fixed.sv
```

For the pre-fix comparison use revision
`2693218a4eaf8e5befd3179a436b08b425340ae3`. This is a **buffer-level**
replay: drain and quiescence stand in for link transitions. It does not send
deactivation/activation messages, program an APB register, run UVM, or
claim UCIe protocol conformance.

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
