#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

if [[ $# -eq 2 && $1 == --aou-rtl ]]; then
    # External source is provided explicitly by the caller, never fetched or
    # vendored by this lab. Keep the integrated upstream UVM flow separate.
    "${VERILATOR:-verilator}" --binary --timing -Wno-fatal --top-module qos_timer_replay \
        -DUSE_PUBLIC_AOU --Mdir "$tmp/obj" tb/qos_timer_replay.sv "$2"
    "$tmp/obj/Vqos_timer_replay"
elif [[ $# -eq 0 ]]; then
    "${IVERILOG:-iverilog}" -g2012 -s qos_timer_replay -o "$tmp/qos" tb/qos_timer_replay.sv
    "${VVP:-vvp}" "$tmp/qos"
    "${IVERILOG:-iverilog}" -g2012 -s qos_timer_replay -DLEGACY_EQUALITY \
        -o "$tmp/qos_old" tb/qos_timer_replay.sv
    if "${VVP:-vvp}" "$tmp/qos_old" > "$tmp/mutant.log" 2>&1; then
        printf 'FAIL: legacy equality mutation escaped\n' >&2
        exit 1
    fi
    grep -F "QoS promotion regression: 2 failed cases" "$tmp/mutant.log"
    grep -F 'MISMATCH occupied=1 resolution=0' "$tmp/mutant.log"
    grep -F 'MISMATCH occupied=5 resolution=4' "$tmp/mutant.log"
else
    printf 'Usage: %s [--aou-rtl /absolute/path/AOU_TX_QOS_BUFFER.sv]\n' "$0" >&2
    exit 2
fi
