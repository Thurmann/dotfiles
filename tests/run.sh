#!/usr/bin/env bash
# Runs every tests/test_*.sh file and reports the combined pass/fail count.
set -u

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
total_pass=0
total_fail=0

for test_file in "$TESTS_DIR"/test_*.sh; do
	[ -e "$test_file" ] || continue
	echo "== $(basename "$test_file")"
	output="$(bash "$test_file" 2>&1)"
	echo "$output"
	pass=$(printf '%s\n' "$output" | grep -c '^PASS ' || true)
	fail=$(printf '%s\n' "$output" | grep -c '^FAIL ' || true)
	total_pass=$((total_pass + pass))
	total_fail=$((total_fail + fail))
done

echo "== total: $total_pass passed, $total_fail failed"
[ "$total_fail" -eq 0 ]
