#!/usr/bin/env bash
# Run every example.
#   ./run-all.sh            all tests, both variants (release, then docker)
#   ./run-all.sh release    all tests, release (static binary) only
#   ./run-all.sh docker     all tests, docker image only
set -u
cd "$(dirname "$0")"
variants=("$@")
[ ${#variants[@]} -eq 0 ] && variants=(release docker)
total_fail=0
for v in "${variants[@]}"; do
    for t in 0[0-9]-*.sh; do
        [ -x "$t" ] || continue
        "./$t" "$v" || total_fail=$((total_fail+1))
    done
done
echo
if [ "$total_fail" -eq 0 ]; then
    echo "ALL EXAMPLES PASSED"
else
    echo "$total_fail script(s) had failures"
    exit 1
fi
