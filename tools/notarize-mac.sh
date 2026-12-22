#!/bin/zsh
# Notarize and staple a signed macOS app zip for release (We Found Adventure, LLC; Developer ID, team 48RK95NHRA).
# Usage: notarize-mac.sh <zip containing one .app>. Rewrites the zip with the stapled app.
# Needs the notarytool keychain profile "wfa-notary" (an App Store Connect API key saved
# with `xcrun notarytool store-credentials wfa-notary`).
# Run from a GUI Terminal session: SSH sessions can't read the login keychain.
set -e
ZIP="${1:?usage: notarize-mac.sh <app.zip>}"
PROFILE="${NOTARY_PROFILE:-wfa-notary}"
if ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  echo "No notarytool profile '$PROFILE': skipping notarization (the app will need right-click > Open on other Macs)"
  exit 0
fi
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait --timeout 2h
TMP="$(mktemp -d)"
ditto -x -k "$ZIP" "$TMP"
APP="$(find "$TMP" -maxdepth 2 -name '*.app' | head -1)"
xcrun stapler staple "$APP"
spctl -a -t exec -vv "$APP"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
rm -rf "$TMP"
echo "Notarized and stapled: $ZIP"
