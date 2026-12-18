#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
build="$(mktemp -d)"
trap 'rm -rf -- "$build"' EXIT

compile() {
    "${IVERILOG:-iverilog}" -g2012 -Wall -s flit_link_tb -o "$build/link.vvp" "$1" tb/flit_link_tb.sv
}

compile rtl/flit_link.sv
for seed in 1 27 2026; do
    "${VVP:-vvp}" "$build/link.vvp" "+seed=$seed" | tee "$build/seed.log"
    # A successful simulator exit is not necessarily a completed scoreboard.
    marker="PASS seed=$seed flits=300/300 stalls=[0-9]+/[0-9]+ drain_refill=[0-9]+/[0-9]+ concurrent=[0-9]+ reset_flush=both async_subcycle=pass"
    if [[ "$(grep -Ecx "$marker" "$build/seed.log")" != 1 ]]; then
        printf 'FAIL: Expected one complete scoreboard verdict for seed %s\n' "$seed" >&2
        exit 1
    fi
done

if [[ "${1:-}" == "--mutation" ]]; then
    # Synthetic corruption in a temporary copy; no changes to tracked RTL.
    sed "s/payload <= in_data;/payload <= in_data ^ 64'h1;/" rtl/flit_link.sv > "$build/mutated.sv"
    grep -Fq "payload <= in_data ^ 64'h1;" "$build/mutated.sv"
    compile "$build/mutated.sv"
    if "${VVP:-vvp}" "$build/link.vvp" +seed=1 > "$build/mutation.log" 2>&1; then
        printf 'FAIL: payload mutation escaped the scoreboard\n' >&2
        exit 1
    fi
    grep -F 'Payload mismatch' "$build/mutation.log"
    printf 'PASS: scoreboard detected the synthetic payload mutation\n'

    # A long reset still works in this mutant, but a short pulse must not.
    sed 's/posedge clk or negedge rst_n/posedge clk/' rtl/flit_link.sv > "$build/sync_reset.sv"
    grep -Fq 'always @(posedge clk) begin' "$build/sync_reset.sv"
    compile "$build/sync_reset.sv"
    if "${VVP:-vvp}" "$build/link.vvp" +seed=1 > "$build/sync_reset.log" 2>&1; then
        printf 'FAIL: synchronous-reset mutation escaped the scoreboard\n' >&2
        exit 1
    fi
    grep -F 'Subcycle reset must discard pending flits' "$build/sync_reset.log"
    printf 'PASS: test detected synchronous-reset substitution\n'

fi
