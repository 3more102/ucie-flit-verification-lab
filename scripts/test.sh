#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
build="$(mktemp -d)"
trap 'rm -rf -- "$build"' EXIT

compile() {
    "${IVERILOG:-iverilog}" -g2012 -P "flit_link_tb.REGISTER_READY=${2:-0}" -Wall -s flit_link_tb -o "$build/link.vvp" "$1" tb/flit_link_tb.sv
}

for registered in 0 1; do
    compile rtl/flit_link.sv "$registered"
    for seed in 1 27 2026; do
        "${VVP:-vvp}" "$build/link.vvp" "+seed=$seed"
    done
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

    # Intentionally reintroduce a combinational downstream-to-upstream path.
    sed 's/(occupancy != 2)/(occupancy != 2 || out_ready)/' rtl/flit_link.sv > "$build/ready_path.sv"
    grep -Fq '(occupancy != 2 || out_ready)' "$build/ready_path.sv"
    compile "$build/ready_path.sv" 1
    if "${VVP:-vvp}" "$build/link.vvp" +seed=1 > "$build/ready_path.log" 2>&1; then
        printf 'FAIL: combinational ready mutation escaped the directed test\n' >&2
        exit 1
    fi
    grep -F 'Full registered-ready link has a ready path or lost the head flit' "$build/ready_path.log"
    printf 'PASS: test detected the synthetic combinational ready path\n'

fi
