#!/usr/bin/env bash
# Self-test for procwatch. Starts a dummy producer, verifies procwatch leaves
# it alone while healthy, then kills it and verifies procwatch restarts it.
# Covers: healthy, dead process, stale output, --check-only, lockfile.
set -u

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROC="$SCRIPT_DIR/procwatch.sh"
TMP="$(mktemp -d /tmp/procwatch-test.XXXXXX)"
trap 'kill "$PRODUCER_PID" 2>/dev/null; rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()   { PASS=$((PASS+1)); echo "PASS: $1"; }
bad()  { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

mkdir -p "$TMP/out"

# Dummy producer: writes a line every second, records its PID.
cat > "$TMP/producer.sh" <<'EOF'
#!/usr/bin/env bash
echo $$ > "$1"
while true; do date +%s >> "$2"; sleep 1; done
EOF
chmod +x "$TMP/producer.sh"
"$TMP/producer.sh" "$TMP/producer.pid" "$TMP/out/data.log" &
PRODUCER_PID=$!
sleep 2

cat > "$TMP/test.conf" <<EOF
PIDFILE="$TMP/producer.pid"
WATCH_DIR="$TMP/out"
MAX_AGE_SEC=5
RESTART_CMD="touch $TMP/restarted"
LOG_FILE="$TMP/watch.log"
LOCK_FILE="$TMP/watch.lock"
EOF

# A) Healthy: producer alive + output fresh -> no restart.
bash "$PROC" --config "$TMP/test.conf"
if [ ! -f "$TMP/restarted" ]; then ok "healthy process is left alone"; else bad "healthy process was restarted"; fi

# B) Dead process, output still fresh -> restart (alive=0).
kill "$PRODUCER_PID" 2>/dev/null; wait "$PRODUCER_PID" 2>/dev/null
bash "$PROC" --config "$TMP/test.conf"
if [ -f "$TMP/restarted" ]; then ok "dead process triggers restart"; else bad "dead process did not trigger restart"; fi
rm -f "$TMP/restarted"

# C) Stale output (producer dead, wait past MAX_AGE_SEC) -> restart.
sleep 6
bash "$PROC" --config "$TMP/test.conf"
if [ -f "$TMP/restarted" ]; then ok "stale output triggers restart"; else bad "stale output did not trigger restart"; fi
rm -f "$TMP/restarted"

# D) --check-only: dead + stale, but no restart.
bash "$PROC" --config "$TMP/test.conf" --check-only
if [ ! -f "$TMP/restarted" ]; then ok "--check-only never restarts"; else bad "--check-only restarted"; fi

# E) Lockfile held by a live process -> exits quietly, no restart.
sleep 30 &
LOCK_HOLDER=$!
echo "$LOCK_HOLDER" > "$TMP/watch.lock"
bash "$PROC" --config "$TMP/test.conf"
if [ ! -f "$TMP/restarted" ]; then ok "active lockfile blocks a second run"; else bad "active lockfile did not block"; fi
kill "$LOCK_HOLDER" 2>/dev/null

echo "----"
echo "PASS: $PASS  FAIL: $FAIL"
[ "$FAIL" = "0" ]
