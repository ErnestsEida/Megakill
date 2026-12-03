#!/usr/bin/env bash
# Runs every automated test suite headless. Usage: tools/run_tests.sh [path/to/godot]
cd "$(dirname "$0")/.."
G="${1:-godot}"
fail=0
run() { echo "== suite $1"; timeout 450 "$G" --headless res://scenes/main.tscn -- --autotest --suite=$1 ${@:2} 2>&1 | grep -E "^(PASS|FAIL)|====|SCRIPT ERROR" ; [ ${PIPESTATUS[0]} -eq 0 ] || fail=1; }
run core --map=res://scripts/tests/test_range_map.gd --no-rounds
run weapons --map=res://scripts/tests/test_range_map.gd --no-rounds
run maps --map=res://scripts/tests/empty_map.gd --no-rounds
run elites --map=res://scripts/tests/test_range_map.gd --no-rounds
for s in enemies_old enemies_new1 enemies_new2 arms weapons3 feel bosses; do [ -f scripts/tests/test_$s.gd ] && run $s --map=res://scripts/tests/test_range_map.gd --no-rounds; done
run stress --map=res://scripts/maps/foundry.gd
run maps3 --map=res://scripts/tests/empty_map.gd --no-rounds
run lobby --map=res://scripts/tests/test_range_map.gd --no-rounds
run avatar --map=res://scripts/tests/test_range_map.gd --no-rounds
for s in run meta menus audio audio03; do [ -f scripts/tests/test_$s.gd ] && run $s; done
echo "== LAN co-op (host + 1 client)"; bash tools/net_test.sh "$G" 1 | grep -E "^== |FAIL|SCRIPT ERROR|-> |ALL|SOME"; [ ${PIPESTATUS[0]} -eq 0 ] || fail=1
echo; [ $fail -eq 0 ] && echo "ALL SUITES PASSED" || echo "SOME SUITES FAILED"; exit $fail
