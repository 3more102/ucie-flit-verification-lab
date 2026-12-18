#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
yosys_bin=${YOSYS:-yosys}

run_sat() {
    "$yosys_bin" -Q -T -p "
        read_verilog -sv \"$1\" formal/flit_link_bounded.sv
        hierarchy -top flit_link_bounded -chparam WIDTH ${2:-64}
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
echo 'PASS: no 64-bit scoreboard mismatch in 8 SAT time steps'
run_sat "$rtl" 128 > "$tmp/wide.log"
if ! grep -q 'no model found: SUCCESS' "$tmp/wide.log"; then
    cat "$tmp/wide.log"
    exit 1
fi
echo 'PASS: no 128-bit scoreboard mismatch in 8 SAT time steps'

# Only an actual counterexample counts, not a parse/tool failure.
reject_mutation() {
    local label=$1 expression=$2
    sed "$expression" "$rtl" > "$tmp/mutated.sv"
    run_sat "$tmp/mutated.sv" "${3:-64}" > "$tmp/mutation.log"
    if ! grep -q 'model found: FAIL' "$tmp/mutation.log"; then
        cat "$tmp/mutation.log"
        exit 1
    fi
    echo "PASS: SAT found a counterexample to $label"
}

reject_mutation 'payload bit corruption' 's/payload <= in_data;/payload <= in_data ^ 1;/'
reject_mutation 'blocking simultaneous drain and refill' 's/(!occupied || out_ready)/(!occupied)/'
reject_mutation 'losing reset gating on valid' 's/out_valid = rst_n \&\& occupied;/out_valid = occupied || !rst_n;/'

# A defect above bit 63 is invisible at the default width.
reject_mutation 'payload corruption above bit 63' "s/payload <= in_data;/payload <= in_data ^ 128'h10000000000000000;/" 128
