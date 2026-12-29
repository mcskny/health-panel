#!/bin/zsh
# Builds the app, installs it as ~/Applications/Health Panel.app and starts it at login. The old app stays if the build fails.
set -e

main() {
  cd "${0:A:h}"
  local config="$HOME/.config/health-panel/config.json"
  if [[ ! -f "$config" ]]; then
    mkdir -p "${config:h}"
    install -m 600 config.example.json "$config"
    echo "Created the settings file: $config"
    echo "Put your server address and key in it, then run ./install.sh again."
    return 0
  fi
  swift build -c release
  local app="$HOME/Applications/Health Panel.app" new="$PWD/.build/Health Panel.app"
  rm -rf "$new"
  mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources" "$HOME/Applications"
  cp .build/release/HealthPanel "$new/Contents/MacOS/"
  cp Info.plist "$new/Contents/"
  cp AppIcon.icns "$new/Contents/Resources/"
  # The app uses these to look for updates.
  /usr/libexec/PlistBuddy -c "Add :HealthPanelRepo string ${PWD:h}" -c "Add :HealthPanelCommit string $(git rev-parse --short HEAD 2>/dev/null || echo unknown)" "$new/Contents/Info.plist"
  codesign --force --sign - "$new"
  # -a: when the update is started from the app, the app is an ancestor of this script and pkill would skip it.
  if pkill -a -x HealthPanel 2>/dev/null; then
    for i in {1..20}; do pgrep -a -x HealthPanel > /dev/null || break; sleep 0.25; done
  fi
  rm -rf "$app"
  mv "$new" "$app"
  local agent="$HOME/Library/LaunchAgents/local.mcskny.saglikmenu.plist"
  mkdir -p "${agent:h}"
  cat > "$agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.mcskny.saglikmenu</string>
<key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>$app</string></array>
<key>RunAtLoad</key><true/>
</dict></plist>
PLIST
  open "$app"
  echo "Installed: $app"
}

main "$@"; exit
