#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
yosys_bin=${YOSYS:-yosys}

run_sat() {
    "$yosys_bin" -Q -T -p "
        read_verilog -sv \"$1\" formal/flit_link_bounded.sv
        prep -top flit_link_bounded -flatten
        async2sync
        sat -seq 8 -set-at 1 rst_n 0 -prove mismatch 0 -show-inputs -show-outputs
    "
}

rtl=rtl/flit_link.sv
run_sat "$rtl" > "$tmp/baseline.log"
if ! grep -q 'no model found: SUCCESS' "$tmp/baseline.log"; then
    cat "$tmp/baseline.log"
    exit 1
fi
echo 'PASS: no scoreboard mismatch in 8 SAT time steps'

# Only an actual counterexample counts, not a parse/tool failure.
reject_mutation() {
    local label=$1 expression=$2
    sed "$expression" "$rtl" > "$tmp/mutated.sv"
    run_sat "$tmp/mutated.sv" > "$tmp/mutation.log"
    if ! grep -q 'model found: FAIL' "$tmp/mutation.log"; then
        cat "$tmp/mutation.log"
        exit 1
    fi
    echo "PASS: SAT found a counterexample to $label"
}

reject_mutation 'payload bit corruption' 's/payload <= in_data;/payload <= in_data ^ 1;/'
reject_mutation 'blocking simultaneous drain and refill' 's/(!occupied || out_ready)/(!occupied)/'
reject_mutation 'losing reset gating on valid' 's/out_valid = rst_n \&\& occupied;/out_valid = occupied || !rst_n;/'
