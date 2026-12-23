#!/bin/bash
# Builds the app and installs it on the iPhone connected to this Mac.
# Run scripts/setup-mac.sh once first.
set -euo pipefail
cd "$(dirname "$0")/../ios"

if [ ! -f Config/Local.xcconfig ]; then
  echo "Run scripts/setup-mac.sh first."; exit 1
fi
XCODEGEN=$(command -v xcodegen || echo .tools/xcodegen/bin/xcodegen)
"$XCODEGEN" --quiet

LIST=$(mktemp)
trap 'rm -f "$LIST"' EXIT
xcrun devicectl list devices --json-output "$LIST" >/dev/null
# A specific phone can be passed by its identifier: install-on-iphone.sh <id>
# (The Python is a quoted string because macOS's bash 3.2 can't parse a heredoc here.)
DEVICE=${1:-}
if [ -z "$DEVICE" ]; then
  DEVICE=$(python3 -c '
import json, sys
devices = json.load(open(sys.argv[1]))["result"]["devices"]
phones = [d for d in devices
          if d.get("hardwareProperties", {}).get("deviceType") == "iPhone"
          and d["hardwareProperties"].get("reality") != "simulated"
          and d.get("connectionProperties", {}).get("pairingState") == "paired"
          and d.get("connectionProperties", {}).get("tunnelState") != "unavailable"]
print(phones[0]["hardwareProperties"]["udid"] if phones else "")
' "$LIST")
fi
if [ -z "$DEVICE" ]; then
  echo "No iPhone found. Connect it with a cable, unlock it, tap Trust, and turn on"
  echo "Settings > Privacy & Security > Developer Mode on the phone. Then run this again."
  exit 1
fi

NUMBER=$(../scripts/build-number.sh next)
echo "Building version $NUMBER for iPhone $DEVICE. The first build takes several minutes."
mkdir -p build
if ! xcodebuild -project PulseBoard.xcodeproj -scheme PulseBoard -destination "id=$DEVICE" \
    -derivedDataPath build/DerivedData -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
    CURRENT_PROJECT_VERSION="$NUMBER" build > build/last-build.log 2>&1; then
  echo "The build failed:"
  grep -E "error:|errSec" build/last-build.log | sort -u | head -30 || true
  echo "Full log: ios/build/last-build.log"
  exit 1
fi

APP=$(find build/DerivedData/Build/Products/Debug-iphoneos -maxdepth 1 -name '*.app' | head -1)
xcrun devicectl device install app --device "$DEVICE" "$APP"
../scripts/build-number.sh save "$NUMBER"
BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
xcrun devicectl device process launch --device "$DEVICE" "$BUNDLE" || echo "Installed. Unlock the phone and open the app."
