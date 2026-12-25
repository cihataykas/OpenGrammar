#!/bin/bash
# Packs build/OpenGrammar.app into build/OpenGrammar.dmg. The name has no version, so that
# releases/latest/download/OpenGrammar.dmg always is the newest one.
# With NOTARY_KEY (path of the .p8 file), NOTARY_KEY_ID and NOTARY_ISSUER_ID set, Apple
# notarizes the app and the image, so they open on any Mac without a warning.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${APP:-build/OpenGrammar.app}"
DMG="build/OpenGrammar.dmg"
AUTHORITY="$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -1)"

notarize() {
  local result
  result="$(xcrun notarytool submit "$1" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" \
    --issuer "$NOTARY_ISSUER_ID" --wait --timeout 30m --output-format json)"
  echo "$result"
  if [ "$(plutil -extract status raw -o - - <<<"$result")" != "Accepted" ]; then
    xcrun notarytool log "$(plutil -extract id raw -o - - <<<"$result")" --key "$NOTARY_KEY" \
      --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" >&2 || true
    exit 1
  fi
}

if [ -n "${NOTARY_KEY:-}" ]; then
  # The app gets its own ticket, so it also opens offline once it is out of the image.
  ditto -c -k --keepParent "$APP" build/notarize.zip
  notarize build/notarize.zip
  rm build/notarize.zip
  xcrun stapler staple "$APP"
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/OpenGrammar.app"
ln -s /Applications "$STAGE/Applications"
cp LICENSE "$STAGE/License.txt"
# Now and then the disk is still busy, above all on the machines of GitHub.
for try in 1 2 3 4 5; do
  hdiutil create -ov -volname OpenGrammar -srcfolder "$STAGE" -format ULFO "$DMG" && break
  if [ "$try" = 5 ]; then exit 1; fi
  sleep $((try * 5))
done

case "$AUTHORITY" in "Developer ID"*) codesign --timestamp --sign "$AUTHORITY" "$DMG" ;; esac
if [ -n "${NOTARY_KEY:-}" ]; then
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG"
fi

(cd build && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
