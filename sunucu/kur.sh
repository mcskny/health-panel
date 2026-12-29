#!/usr/bin/env bash
# Alıcıyı ~/saglik altına kurar, anahtar üretir ve systemd servisini başlatır. Yeniden çalıştırmak günceller; veri ve ayar korunur.
# Yalnız dosyaları kurmak için: ./kur.sh --servissiz
set -euo pipefail
cd "$(dirname "$0")"
HEDEF="$HOME/saglik"
python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))' || { echo "Python 3.10 ya da üstü gerekli"; exit 1; }
mkdir -p "$HEDEF"; chmod 700 "$HEDEF"
install -m 644 alici.py puan.py "$HEDEF/"
[[ -f "$HEDEF/ayar.json" ]] || install -m 644 ayar.ornek.json "$HEDEF/ayar.json"
if [[ ! -s "$HEDEF/anahtar" ]]; then
  (umask 077; python3 -c 'import secrets; print(secrets.token_urlsafe(32))' > "$HEDEF/anahtar")
fi
if [[ "${1:-}" != "--servissiz" ]]; then
  sudo tee /etc/systemd/system/saglik-alici.service > /dev/null <<BIRIM
[Unit]
Description=Saglik verisi alicisi (HC Webhook)
After=network-online.target

[Service]
User=$(id -un)
ExecStart=/usr/bin/python3 -I $HEDEF/alici.py
Restart=always
RestartSec=5
MemoryMax=150M

[Install]
WantedBy=multi-user.target
BIRIM
  sudo systemctl daemon-reload
  sudo systemctl enable saglik-alici
  sudo systemctl restart saglik-alici
fi
echo "kuruldu: $HEDEF"
echo "anahtarı görmek için: cat $HEDEF/anahtar"
