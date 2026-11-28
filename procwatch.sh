#!/usr/bin/env bash
#
# procwatch - tiny watchdog for long-running processes.
#
# A process can die silently, or freeze without exiting (alive but producing
# nothing). Checking the PID alone misses the second case. procwatch checks
# both:
#   1. the process is alive (PID file points at a running process), and
#   2. its output is fresh (the newest file in WATCH_DIR - or WATCH_FILE -
#      was modified within MAX_AGE_SEC).
#
# If either check fails, it runs RESTART_CMD (unless --check-only is given).
# Safe to run from cron every minute or two; a lockfile prevents overlapping
# runs, and a stale lock (owner process gone) is removed.
#
# Configuration: a shell file that sets PIDFILE, WATCH_DIR (or WATCH_FILE),
# MAX_AGE_SEC, RESTART_CMD, LOG_FILE and LOCK_FILE. See procwatch.conf.example.
#
# Usage:
#   procwatch.sh --config /etc/procwatch/myservice.conf
#   procwatch.sh --config ./procwatch.conf --check-only
#
# Exit codes: 0 = healthy (or check-only run),
#             1 = usage/config error, 2 = restart command failed.
#
set -u

VERSION="1.0.0"
CONFIG=""
CHECK_ONLY=0
VERBOSE=0

log() {
  local line
  line="$(date '+%F %T') procwatch: $1"
  [ "$VERBOSE" = "1" ] && echo "$line"
  [ -n "${LOG_FILE:-}" ] && echo "$line" >> "$LOG_FILE"
}

die() { echo "procwatch: error: $*" >&2; exit 1; }

usage() {
  cat <<EOF
procwatch $VERSION - watchdog for long-running processes.

Usage:
  procwatch.sh --config FILE [--check-only] [--verbose]
  procwatch.sh --help | --version

Options:
  --config FILE   config file (required). See procwatch.conf.example.
  --check-only    only check, never run the restart command.
  --verbose       also print log lines to stdout.
  --help          show this help.
  --version       show the version.
EOF
  exit 0
}

while [ $# -gt 0 ]; do
  case "$1" in
    --config)    [ $# -ge 2 ] || die "--config needs a file"; CONFIG="$2"; shift 2 ;;
    --check-only) CHECK_ONLY=1; shift ;;
    --verbose)    VERBOSE=1; shift ;;
    --help)       usage ;;
    --version)    echo "procwatch $VERSION"; exit 0 ;;
    *)            die "unknown argument: $1 (see --help)" ;;
  esac
done

[ -n "$CONFIG" ] || die "missing --config FILE (see --help)"
[ -f "$CONFIG" ] || die "config file not found: $CONFIG"

# shellcheck disable=SC1090
. "$CONFIG"

[ -n "${PIDFILE:-}" ] || die "PIDFILE is not set in $CONFIG"
[ -n "${RESTART_CMD:-}" ] || die "RESTART_CMD is not set in $CONFIG"
if [ -z "${WATCH_DIR:-}" ] && [ -z "${WATCH_FILE:-}" ]; then
  die "set WATCH_DIR or WATCH_FILE in $CONFIG"
fi
MAX_AGE_SEC="${MAX_AGE_SEC:-90}"
LOG_FILE="${LOG_FILE:-}"
LOCK_FILE="${LOCK_FILE:-${PIDFILE}.lock}"

# Lock: if another run is in progress, leave quietly. A lock whose owner is
# gone is stale and gets removed.
if [ -e "$LOCK_FILE" ]; then
  oldpid="$(cat "$LOCK_FILE" 2>/dev/null)"
  if [ -n "$oldpid" ] && kill -0 "$oldpid" 2>/dev/null; then
    log "another procwatch run is in progress (pid $oldpid), exiting"
    exit 0
  fi
  rm -f "$LOCK_FILE"
fi
echo "$$" > "$LOCK_FILE"
trap 'rm -f "$LOCK_FILE"' EXIT

NOW="$(date +%s)"

# 1) Is the process alive?
ALIVE=0
if [ -f "$PIDFILE" ]; then
  P="$(cat "$PIDFILE" 2>/dev/null)"
  if [ -n "$P" ] && kill -0 "$P" 2>/dev/null; then
    ALIVE=1
  fi
fi

# 2) Is its output fresh?
FRESH=0
TARGET=""
if [ -n "${WATCH_FILE:-}" ]; then
  TARGET="$WATCH_FILE"
elif [ -n "${WATCH_DIR:-}" ]; then
  TARGET="$(find "$WATCH_DIR" -maxdepth 1 -type f -printf '%T@ %p\n' 2>/dev/null \
    | sort -rn | head -1 | cut -d' ' -f2-)"
fi
if [ -n "$TARGET" ] && [ -e "$TARGET" ]; then
  MT="$(stat -c %Y "$TARGET" 2>/dev/null)"
  if [ -n "$MT" ] && [ $((NOW - MT)) -lt "$MAX_AGE_SEC" ]; then
    FRESH=1
  fi
fi

if [ "$ALIVE" = "1" ] && [ "$FRESH" = "1" ]; then
  log "OK (alive, output fresh)"
  exit 0
fi

log "UNHEALTHY (alive=$ALIVE fresh=$FRESH) - restarting"
if [ "$CHECK_ONLY" = "1" ]; then
  log "check-only: restart skipped"
  exit 0
fi

# shellcheck disable=SC2086
if eval "$RESTART_CMD"; then
  log "restart command finished OK"
  exit 0
else
  rc=$?
  log "restart command FAILED (exit $rc)"
  exit 2
fi
