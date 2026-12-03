#!/usr/bin/env bash
# LAN co-op multi-process tests: one host + N clients on localhost, each a headless Godot process.
# Usage: tools/net_test.sh [godot] [clients=1] [suite ...]      (default suites: all scripts/tests/test_net_*.gd)
# Example: tools/net_test.sh godot 3 net_join net_sync
# Logs: /tmp/megakill_net/<suite>_<n>c_{host,c0,c1..}.log. Fails on any FAIL line, SCRIPT ERROR, timeout or bad exit code.
cd "$(dirname "$0")/.."
G="${1:-godot}"
N="${2:-1}"
shift 2 2>/dev/null
SUITES=("$@")
if [ ${#SUITES[@]} -eq 0 ]; then
	for f in scripts/tests/test_net_*.gd; do
		s=$(basename "$f" .gd); s=${s#test_}
		[ "$s" = "net_common" ] || SUITES+=("$s")
	done
fi
LOGDIR=/tmp/megakill_net; mkdir -p "$LOGDIR"
TIMEOUT=${NET_TEST_TIMEOUT:-240}
fail=0

run_suite() {
	local suite=$1
	local port=$((25000 + RANDOM % 20000))
	local base="$LOGDIR/${suite}_${N}c"
	local args="--autotest --suite=$suite --net-clients=$N --net-port=$port"
	echo "== $suite  ($N client(s), port $port)"
	timeout $TIMEOUT "$G" --headless res://scenes/main.tscn -- $args --net-role=host > "$base"_host.log 2>&1 &
	local pids=($!)
	sleep 0.5
	for ((i = 0; i < N; i++)); do
		timeout $TIMEOUT "$G" --headless res://scenes/main.tscn -- $args --net-role=client --net-index=$i > "$base"_c$i.log 2>&1 &
		pids+=($!)
	done
	local sfail=0 k=0
	for pid in "${pids[@]}"; do
		wait $pid; local code=$?
		local who=host; [ $k -gt 0 ] && who=c$((k - 1))
		local log="$base"_$who.log
		grep -E "^(PASS|FAIL)|SCRIPT ERROR" "$log" | sed "s/^/   /"
		if [ $code -ne 0 ] || grep -qE "^FAIL|SCRIPT ERROR" "$log"; then
			echo "   !! $who failed (exit $code, log $log)"; sfail=1
		fi
		k=$((k + 1))
	done
	[ $sfail -eq 0 ] && echo "   -> $suite OK" || fail=1
}

for s in "${SUITES[@]}"; do run_suite "$s"; done
echo; [ $fail -eq 0 ] && echo "ALL NET SUITES PASSED ($N client(s))" || echo "SOME NET SUITES FAILED ($N client(s))"
exit $fail
