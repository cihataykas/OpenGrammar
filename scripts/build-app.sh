#!/bin/bash
# Builds build/OpenGrammar.app. Needs Xcode with the Metal toolchain:
#   xcodebuild -downloadComponent MetalToolchain
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIGURATION="${CONFIGURATION:-Release}"
PRODUCTS="build/DerivedData/Build/Products/$CONFIGURATION"
APP="${APP:-build/OpenGrammar.app}"

LOG="build/build.log"
mkdir -p build
if ! xcodebuild -scheme OpenGrammar -configuration "$CONFIGURATION" \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData \
  -skipMacroValidation -skipPackagePluginValidation build >"$LOG" 2>&1; then
  grep -E "error:" "$LOG" | sort -u | head -30
  echo "Build failed, see $LOG" >&2
  exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$PRODUCTS/OpenGrammar" "$APP/Contents/MacOS/OpenGrammar"
cp -R Resources/en.lproj Resources/tr.lproj "$APP/Contents/Resources/"
# A release sets the version. Other builds carry the one of the last release.
VERSION="${VERSION:-$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)}"
if [ -n "$VERSION" ]; then
  plutil -replace CFBundleShortVersionString -string "${VERSION#v}" "$APP/Contents/Info.plist"
fi
# Every build gets a higher number than the one before it. Version 0.1.0 had 24, and the
# history started again after it.
plutil -replace CFBundleVersion -string "$((100 + $(git rev-list --count HEAD 2>/dev/null || echo 1)))" \
  "$APP/Contents/Info.plist"

# The Icon Composer document becomes the Liquid Glass icon with its dark and clear looks.
xcrun actool Resources/AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon \
  --platform macosx --minimum-deployment-target 26.0 --errors \
  --output-partial-info-plist build/icon.plist >build/icon.log ||
  { cat build/icon.log >&2; exit 1; }

cp LICENSE "$APP/Contents/Resources/License.txt"
scripts/collect-licenses.sh >"$APP/Contents/Resources/ThirdPartyLicenses.txt"
# The Metal shaders and the tokenizer files of the packages.
find "$PRODUCTS" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/Contents/Resources/" \;

# A real certificate keeps the accessibility permission across builds. Without one the app
# is signed for this Mac only, and macOS asks for the permission again after every build.
# Developer ID comes first, so that a build from here and the released app count as the same.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning |
  grep -oE '"(Developer ID Application|Apple Development)[^"]*"' | sort -r | head -1 | tr -d '"' || true)}"
# Apple only notarizes signatures with a time stamp.
STAMP="--timestamp=none"
case "$IDENTITY" in "Developer ID"*) STAMP="--timestamp" ;; esac
codesign --force --options runtime "$STAMP" --sign "${IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
echo "$APP ($(du -sh "$APP" | cut -f1 | tr -d ' '), signed: ${IDENTITY:-ad hoc})"
