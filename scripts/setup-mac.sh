#!/bin/bash
# One-time setup for a new Mac. Safe to run again.
#   scripts/setup-mac.sh                       asks for your Team ID and bundle prefix
#   scripts/setup-mac.sh <TEAM_ID> <PREFIX> [SUPPORT_EMAIL]
#                                              e.g. ABCDE12345 com.yourname me@example.com
set -euo pipefail
cd "$(dirname "$0")/../ios"

# 1. Xcode
if ! /usr/bin/xcodebuild -version >/dev/null 2>&1; then
  if [ -d /Applications/Xcode.app ]; then
    echo "Xcode is installed but not selected. Run this, then run setup again:"
    echo "  sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept"
  else
    echo "Install Xcode from the App Store, open it once, choose iOS and watchOS when it"
    echo "asks what to install, then run this again."
  fi
  exit 1
fi
XCODE=$(xcodebuild -version | awk 'NR==1 {print $2}')
if [ "${XCODE%%.*}" -lt 26 ]; then echo "This project needs Xcode 26 or later. You have $XCODE."; exit 1; fi
echo "Xcode $XCODE"
# Xcode lists platforms it hasn't downloaded, so look for the installed ones.
RUNTIMES=$(xcrun simctl list runtimes)
for platform in iOS watchOS; do
  if ! grep -q "^$platform " <<<"$RUNTIMES"; then
    echo "Downloading $platform support for Xcode (several GB)…"
    xcodebuild -downloadPlatform "$platform"
  fi
done

# 2. XcodeGen, which creates the Xcode project from project.yml
if ! command -v xcodegen >/dev/null && [ ! -x .tools/xcodegen/bin/xcodegen ]; then
  VERSION=2.46.0
  SHA=4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806
  echo "Getting XcodeGen ${VERSION}…"
  mkdir -p .tools
  curl -fsSL -o .tools/xcodegen.zip "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
  if ! echo "$SHA  .tools/xcodegen.zip" | shasum -a 256 -c - >/dev/null; then
    rm .tools/xcodegen.zip
    echo "The XcodeGen download doesn't match its checksum. Nothing was installed."; exit 1
  fi
  unzip -qo .tools/xcodegen.zip -d .tools
  rm .tools/xcodegen.zip
fi

# 3. Your identifiers, kept out of the public repository
if [ ! -f Config/Local.xcconfig ] || [ $# -ge 2 ]; then
  TEAM=${1:-}; PREFIX=${2:-}
  [ -n "$TEAM" ] || read -r -p "Apple Team ID (10 characters): " TEAM
  [ -n "$PREFIX" ] || read -r -p "Bundle prefix (e.g. com.yourname): " PREFIX
  if ! [[ "$TEAM" =~ ^[A-Z0-9]{10}$ ]]; then echo "That Team ID doesn't look right: $TEAM"; exit 1; fi
  if ! [[ "$PREFIX" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]]; then echo "That prefix doesn't look right: $PREFIX"; exit 1; fi
  # Optional. Shown in the app's legal pages; keeps the address already saved here.
  EMAIL=${3:-$(sed -n 's/^SUPPORT_EMAIL = //p' Config/Local.xcconfig 2>/dev/null || true)}
  if [ -n "$EMAIL" ] && ! [[ "$EMAIL" =~ ^[^[:space:]/@]+@[^[:space:]/@]+$ ]]; then echo "That email doesn't look right: $EMAIL"; exit 1; fi
  NUMBER=$(sed -n 's/^CURRENT_PROJECT_VERSION = //p' Config/Local.xcconfig 2>/dev/null || true)
  FOOD_KEY=$(sed -n 's/^FDC_API_KEY = //p' Config/Local.xcconfig 2>/dev/null || true)
  {
    printf 'TEAM_ID = %s\nBUNDLE_ID_PREFIX = %s\n' "$TEAM" "$PREFIX"
    if [ -n "$EMAIL" ]; then printf 'SUPPORT_EMAIL = %s\n' "$EMAIL"; fi
    if [ -n "$FOOD_KEY" ]; then printf 'FDC_API_KEY = %s\n' "$FOOD_KEY"; fi
    if [ -n "$NUMBER" ]; then printf 'CURRENT_PROJECT_VERSION = %s\n' "$NUMBER"; fi
  } > Config/Local.xcconfig.new
  mv Config/Local.xcconfig.new Config/Local.xcconfig
fi

# 4. Generate the project
"$(command -v xcodegen || echo .tools/xcodegen/bin/xcodegen)" --quiet

cat <<'DONE'

Ready. Two things only you can do:
  1. In Xcode, open Settings > Accounts and add your Apple Account.
  2. Connect your iPhone with a cable, unlock it and tap Trust.

Then install the app:
  scripts/install-on-iphone.sh
DONE
