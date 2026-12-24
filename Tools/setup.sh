#!/bin/bash
# Run once on your Mac, with the iPhone plugged in and unlocked.
set -euo pipefail
cd "$(dirname "$0")/.."
state="$HOME/Library/Application Support/Onward"; mkdir -p "$state"
stop() { echo "$1"; exit 1; }

xcode=$(xcodebuild -version 2>/dev/null | awk 'NR==1{print $2}') || true
[[ -n "$xcode" ]] || stop "Install Xcode from the App Store and open it once, then run this again."
[[ "$(printf '%s\n27.1\n' "$xcode" | sort -V | head -1)" == 27.1 ]] || stop "You have Xcode $xcode. This needs 27.1 or later."

team=$(security find-certificate -a -c "Apple Development" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | sed -nE 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/p' | head -1)
[[ -n "$team" ]] || stop "In Xcode, open Settings, Apple Accounts, and sign in. Then pick Manage Certificates, press + and choose Apple Development. Then run this again."
echo "DEVELOPMENT_TEAM = $team" > Config/Local.xcconfig

xcrun devicectl list devices --json-output "$state/devices.json" >/dev/null
phone=$(python3 - "$state/devices.json" <<'P'
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    if d.get("hardwareProperties", {}).get("deviceType") == "iPhone": print(d["hardwareProperties"]["udid"]); break
P
)
rm -f "$state/devices.json"
[[ -n "$phone" ]] || stop "Can't see your iPhone. Plug it in, unlock it, tap Trust, and turn on Developer Mode in Settings, Privacy & Security."
echo "$phone" > "$state/phone"

Tools/push.sh now

plist="$HOME/Library/LaunchAgents/app.onward.push.plist"; mkdir -p "$(dirname "$plist")"
cat > "$plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>app.onward.push</string>
<key>ProgramArguments</key><array><string>$PWD/Tools/push.sh</string></array>
<key>StartInterval</key><integer>3600</integer>
<key>StandardOutPath</key><string>$state/log.txt</string>
<key>StandardErrorPath</key><string>$state/log.txt</string>
</dict></plist>
P
launchctl bootout "gui/$UID/app.onward.push" 2>/dev/null || true
launchctl bootstrap "gui/$UID" "$plist"
echo "Done. Horizon is on your home screen, and this Mac will keep it updated."
echo "If it won't open the first time, go to Settings, General, VPN & Device Management, and trust yourself."
