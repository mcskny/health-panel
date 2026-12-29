#!/bin/zsh
# Derler, ~/Applications/Sağlık.app olarak kurar ve oturum açılışında başlatır.
set -e
cd "$(dirname "$0")"
AYAR="$HOME/.config/saglik-paneli/ayar.json"
if [[ ! -f "$AYAR" ]]; then
  mkdir -p "${AYAR:h}"
  install -m 600 ayar.ornek.json "$AYAR"
  echo "Ayar dosyası oluşturuldu: $AYAR"
  echo "Sunucu adresini ve anahtarı yaz, sonra ./kur.sh'yi yeniden çalıştır."
  exit 0
fi
swift build -c release
APP="$HOME/Applications/Sağlık.app"
pkill -x SaglikMenu 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/SaglikMenu "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
if [[ -f AppIcon.icns ]]; then cp AppIcon.icns "$APP/Contents/Resources/"; fi
codesign --force --sign - "$APP"
PL="$HOME/Library/LaunchAgents/local.mcskny.saglikmenu.plist"
cat > "$PL" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.mcskny.saglikmenu</string>
<key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>$APP</string></array>
<key>RunAtLoad</key><true/>
</dict></plist>
PLIST
open "$APP"
echo "kuruldu: $APP"
