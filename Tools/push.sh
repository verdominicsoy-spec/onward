#!/bin/bash
# Gets the newest version and puts it on your iPhone. Does nothing if the phone already has it and isn't close to expiring.
# Runs by itself every hour once Tools/setup.sh is done. Run it with "now" to install regardless.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin"
state="$HOME/Library/Application Support/Onward"; mkdir -p "$state"

git pull --ff-only --quiet 2>/dev/null || echo "Couldn't check for updates, using what's here."
have=$(cat "$state/installed" 2>/dev/null || true)
want=$(git rev-parse HEAD)
age=$(( $(date +%s) - $(stat -f %m "$state/installed" 2>/dev/null || echo 0) ))
# Free signing lasts 7 days, so renew after 3 to leave room for a few nights away.
if [[ "${1:-}" != now && "$have" == "$want" && $age -lt 259200 ]]; then exit 0; fi

phone=$(cat "$state/phone")
if ! xcrun devicectl device info details --device "$phone" --timeout 20 >/dev/null 2>&1; then echo "$(date) iPhone isn't nearby, trying again later."; exit 0; fi

# Builds for this exact phone, because a new team can't make a signing profile until its first device is registered.
xcodebuild -project Onward.xcodeproj -scheme Onward -configuration Release -destination "id=$phone" -destination-timeout 60 \
  -derivedDataPath build -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet build
xcrun devicectl device install app --device "$phone" build/Build/Products/Release-iphoneos/Onward.app >/dev/null
echo "$want" > "$state/installed"
echo "$(date) Installed version $(sed -n 's/^MARKETING_VERSION = //p' Config/Version.xcconfig)"
