#!/usr/bin/env bash
# Installs or updates the receiver, creates a key and starts the systemd service. Data, key and settings are kept.
#   ./install.sh               install to ~/health-panel-data (first run) or to the folder chosen before
#   ./install.sh --no-service  copy the files only
# The folder and service name are remembered in install.env; set HEALTH_DIR or SERVICE before the first run to choose others.
set -euo pipefail

main() {
  cd "$(dirname "$0")"
  if [[ -f install.env ]]; then source ./install.env; fi
  HEALTH_DIR="${HEALTH_DIR:-$HOME/health-panel-data}"; SERVICE="${SERVICE:-health-panel}"
  python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))' || { echo "Python 3.10 or newer is required"; return 1; }
  python3 -m unittest -q 2>&1 | tail -20 || { echo "Tests failed; nothing was installed."; return 1; }
  mkdir -p "$HEALTH_DIR"; chmod 700 "$HEALTH_DIR"
  install -m 644 receiver.py score.py "$HEALTH_DIR/"
  [[ -f "$HEALTH_DIR/config.json" ]] || install -m 644 config.example.json "$HEALTH_DIR/config.json"
  if [[ ! -s "$HEALTH_DIR/key" ]]; then
    (umask 077; python3 -c 'import secrets; print(secrets.token_urlsafe(32))' > "$HEALTH_DIR/key")
  fi
  printf 'HEALTH_DIR=%q\nSERVICE=%q\n' "$HEALTH_DIR" "$SERVICE" > install.env
  if [[ "${1:-}" != --no-service ]]; then
    sudo tee "/etc/systemd/system/$SERVICE.service" > /dev/null <<UNIT
[Unit]
Description=Health Panel receiver
After=network-online.target

[Service]
User=$(id -un)
ExecStart=/usr/bin/python3 -I $HEALTH_DIR/receiver.py
Restart=always
RestartSec=5
MemoryMax=150M

[Install]
WantedBy=multi-user.target
UNIT
    sudo systemctl daemon-reload
    sudo systemctl enable --quiet "$SERVICE"
    sudo systemctl restart "$SERVICE"
    python3 -I "$HEALTH_DIR/receiver.py" ping || { echo "The service did not start: journalctl -u $SERVICE -n 50"; return 1; }
  fi
  echo "Installed: $HEALTH_DIR"
  echo "To see your key: cat $HEALTH_DIR/key"
}

main "$@"; exit
