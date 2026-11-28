#!/usr/bin/env bash
# Installs procwatch on Linux: script to /usr/local/sbin, example config to
# /etc/procwatch/. Run as root.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
BIN="/usr/local/sbin/procwatch.sh"
CONF_DIR="/etc/procwatch"

[ "$(id -u)" = "0" ] || { echo "install.sh: run as root" >&2; exit 1; }

install -m 755 "$SRC_DIR/procwatch.sh" "$BIN"
mkdir -p "$CONF_DIR"
if [ ! -f "$CONF_DIR/procwatch.conf.example" ]; then
  install -m 644 "$SRC_DIR/procwatch.conf.example" "$CONF_DIR/procwatch.conf.example"
fi

echo "procwatch installed to $BIN"
echo "Example config: $CONF_DIR/procwatch.conf.example"
echo
echo "Next steps:"
echo "  1. cp $CONF_DIR/procwatch.conf.example $CONF_DIR/myservice.conf"
echo "  2. Edit $CONF_DIR/myservice.conf (PIDFILE, WATCH_DIR, RESTART_CMD)."
echo "  3. Add to root crontab (every 2 minutes):"
echo "       */2 * * * * root $BIN --config $CONF_DIR/myservice.conf"
