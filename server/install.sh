#!/usr/bin/env bash
# Installs or updates the receiver, creates a key and starts the systemd service. Data, key and settings are kept.
#   ./install.sh               install to ~/health-panel-data (first run) or to the folder chosen before
#   ./install.sh --no-service  copy the files only
# The folder and service name are remembered in install.env; set HEALTH_DIR or SERVICE before the first run to choose others.
# Run it again after changing "vault" or "notes_path" in config.json: the service can write only to the folders set here.
set -euo pipefail

# Only a real folder of its own, inside the home folder or a usual data location; never a system folder or a link to one.
path_ok() {
  [[ "$1" =~ ^/[A-Za-z0-9._/@+-]+$ && "$1/" != */../* ]] || return 1
  local real; real=$(realpath -m "$1" 2>/dev/null || echo "$1")
  case "$real" in "$(realpath "$HOME")"/?*|/srv/?*|/opt/?*|/var/lib/?*|/mnt/?*|/data/?*) ;; *) return 1 ;; esac
}

main() {
  cd "$(dirname "$0")"
  umask 077
  unset HEALTH_DATA HEALTH_PORT
  if [[ -f install.env ]]; then
    # Read as text, never run as code.
    HEALTH_DIR=$(sed -n 's/^HEALTH_DIR=//p' install.env); SERVICE=$(sed -n 's/^SERVICE=//p' install.env)
  fi
  HEALTH_DIR="${HEALTH_DIR:-$HOME/health-panel-data}"; SERVICE="${SERVICE:-health-panel}"
  path_ok "$HEALTH_DIR" || { echo "HEALTH_DIR must be a folder inside your home folder, /srv, /opt, /var/lib, /mnt or /data, without spaces: $HEALTH_DIR"; return 1; }
  [[ "$SERVICE" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || { echo "SERVICE may contain only letters, digits, - and _"; return 1; }
  python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))' || { echo "Python 3.10 or newer is required"; return 1; }
  python3 -m unittest -q 2>&1 | tail -20 || { echo "Tests failed; nothing was installed."; return 1; }
  mkdir -p "$HEALTH_DIR"; chmod 700 "$HEALTH_DIR"
  install -m 600 receiver.py score.py "$HEALTH_DIR/"
  [[ -f "$HEALTH_DIR/config.json" ]] || install -m 600 config.example.json "$HEALTH_DIR/config.json"
  if [[ ! -s "$HEALTH_DIR/key" ]]; then
    rm -f "$HEALTH_DIR/key"
    python3 -c 'import secrets; print(secrets.token_urlsafe(32))' > "$HEALTH_DIR/key"
  fi
  chmod 600 "$HEALTH_DIR/key" "$HEALTH_DIR/config.json"
  printf 'HEALTH_DIR=%s\nSERVICE=%s\n' "$HEALTH_DIR" "$SERVICE" > install.env
  if [[ "${1:-}" != --no-service ]]; then
    local notes unit new
    notes=$(python3 -I "$HEALTH_DIR/receiver.py" notes-path)
    path_ok "$notes" || { echo "The notes folder must be inside your home folder, /srv, /opt, /var/lib, /mnt or /data, without spaces: $notes"; return 1; }
    mkdir -p "$notes"
    unit="/etc/systemd/system/$SERVICE.service"
    if [[ -f "$unit" ]] && ! grep -q "^Description=Health Panel receiver$" "$unit"; then
      echo "$SERVICE is already the name of another service; choose another with SERVICE=name."; return 1
    fi
    # The service sees only its own folder and the notes folder, cannot gain rights (sudo) and can talk only to this machine.
    new="[Unit]
Description=Health Panel receiver
After=network-online.target

[Service]
User=$(id -un)
ExecStart=/usr/bin/python3 -I $HEALTH_DIR/receiver.py
Restart=always
RestartSec=5
MemoryMax=300M
TasksMax=64
UMask=0077
NoNewPrivileges=yes
CapabilityBoundingSet=
ProtectSystem=strict
ProtectHome=tmpfs
BindPaths=$HEALTH_DIR $notes
PrivateTmp=yes
PrivateDevices=yes
ProtectProc=invisible
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectKernelLogs=yes
ProtectControlGroups=yes
ProtectClock=yes
ProtectHostname=yes
RestrictAddressFamilies=AF_INET AF_UNIX
IPAddressDeny=any
IPAddressAllow=localhost
RestrictNamespaces=yes
RestrictRealtime=yes
RestrictSUIDSGID=yes
LockPersonality=yes
MemoryDenyWriteExecute=yes
SystemCallArchitectures=native
SystemCallFilter=@system-service

[Install]
WantedBy=multi-user.target"
    if [[ "$(cat "$unit" 2>/dev/null)" != "$new" ]]; then
      sudo tee "$unit" > /dev/null <<< "$new"
      sudo chmod 644 "$unit"
      sudo systemctl daemon-reload
      sudo systemctl enable --quiet "$SERVICE"
    fi
    sudo systemctl restart "$SERVICE"
    python3 -I "$HEALTH_DIR/receiver.py" ping || { echo "The service did not start: journalctl -u $SERVICE -n 50"; return 1; }
  fi
  echo "Installed: $HEALTH_DIR"
  echo "To see your key: cat $HEALTH_DIR/key"
}

main "$@"; exit
