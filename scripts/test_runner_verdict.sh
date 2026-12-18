#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
export REAL_VVP="${VVP:-vvp}"
cat > "$work/vvp-wrapper" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${2:-}" != '+seed=1' ]]; then
    exec "$REAL_VVP" "$@"
fi
case "$MODE" in
    omitted) exit 0 ;;
    wrong-seed) exec "$REAL_VVP" "$1" '+seed=27' ;;
    duplicate)
        "$REAL_VVP" "$@"
        exec "$REAL_VVP" "$@"
        ;;
esac
WRAPPER
chmod +x "$work/vvp-wrapper"

failures=0
for mode in omitted wrong-seed duplicate; do
    if MODE="$mode" VVP="$work/vvp-wrapper" bash scripts/test.sh > "$work/run.log" 2>&1; then
        printf 'FAIL: baseline runner accepted %s completion evidence\n' "$mode" >&2
        failures=$((failures + 1))
    elif ! grep -Fq 'Expected one complete scoreboard verdict for seed 1' "$work/run.log"; then
        cat "$work/run.log" >&2
        printf 'FAIL: runner refused %s for an unrelated reason\n' "$mode" >&2
        failures=$((failures + 1))
    else
        printf 'PASS: runner rejected %s completion evidence\n' "$mode"
    fi
done
(( failures == 0 ))
