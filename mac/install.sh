#!/bin/zsh
# Builds the app, installs it as ~/Applications/Health Panel.app and starts it at login. The old app stays if the build fails.
set -e
cd "${0:A:h}"

main() {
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
  plutil -insert HealthPanelRepo -string "${PWD:h}" "$new/Contents/Info.plist"
  plutil -insert HealthPanelCommit -string "$(git rev-parse --short HEAD 2>/dev/null || echo unknown)" "$new/Contents/Info.plist"
  codesign --force --sign - "$new"
  # -a: when the update is started from the app, the app is an ancestor of this script and pkill would skip it.
  if pkill -a -U "$UID" -x HealthPanel 2>/dev/null; then
    for i in {1..20}; do pgrep -a -U "$UID" -x HealthPanel > /dev/null || break; sleep 0.25; done
  fi
  rm -rf "$app"
  mv "$new" "$app"
  local agent="$HOME/Library/LaunchAgents/local.mcskny.saglikmenu.plist"
  mkdir -p "${agent:h}"
  plutil -create xml1 "$agent"
  plutil -insert Label -string local.mcskny.saglikmenu "$agent"
  plutil -insert RunAtLoad -bool true "$agent"
  plutil -insert ProgramArguments -array "$agent"
  for x in /usr/bin/open -a "$app"; do plutil -insert ProgramArguments -string "$x" -append "$agent"; done
  open "$app"
  echo "Installed: $app"
}

main "$@"; exit
