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
    "${VVP:-vvp}" "$build/link.vvp" "+seed=$seed"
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
fi
