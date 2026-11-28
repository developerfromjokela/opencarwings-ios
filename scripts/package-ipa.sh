#!/usr/bin/env bash
# Builds an IPA for sideloading (Sideloadly / free Apple ID). Runs on macOS with Xcode.
# The app is ad-hoc signed only so its entitlements travel with it; Sideloadly
# re-signs everything with your Apple ID and rewrites the bundle/group IDs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
OUT="$BUILD/ipa"
rm -rf "$OUT" && mkdir -p "$OUT"
xcodebuild -version

xcodebuild \
  -project "$ROOT/OpenCARWINGS.xcodeproj" \
  -scheme OpenCARWINGS \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM="" \
  ${OCW_EXTRA_BUILD_SETTINGS:-} \
  build > "$BUILD/xcodebuild.log" 2>&1 || {
    echo "::group::Last 60 log lines"; tail -n 60 "$BUILD/xcodebuild.log"; echo "::endgroup::"
    echo "===== BUILD ERRORS ====="
    grep -E "error:|\*\* BUILD FAILED" "$BUILD/xcodebuild.log" | sort -u | head -n 40
    exit 1
  }

APP="$(find "$BUILD/DerivedData/Build/Products/Release-iphoneos" -maxdepth 1 -name '*.app' | head -n1)"
[ -d "$APP" ] || { echo "No .app produced" >&2; exit 1; }

mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/"
APP="$OUT/Payload/$(basename "$APP")"

# Free Apple IDs cannot use push notifications; drop that entitlement and
# resolve the $(AppIdentifierPrefix) placeholder (Sideloadly adds the real team prefix).
prep_ents() {
  local src="$1" dst="$2"
  cp "$src" "$dst"
  /usr/libexec/PlistBuddy -c "Delete :aps-environment" "$dst" 2>/dev/null || true
  sed -i '' 's/\$(AppIdentifierPrefix)//g' "$dst"
}

TMP="$(mktemp -d)"
prep_ents "$ROOT/WidgetExtExtension.entitlements" "$TMP/widget.plist"
prep_ents "$ROOT/SendToCarExtension/SendToCarExtension.entitlements" "$TMP/share.plist"
prep_ents "$ROOT/OpenCARWINGS/OpenCARWINGS.entitlements" "$TMP/app.plist"

for ext in "$APP"/PlugIns/*.appex; do
  [ -d "$ext" ] || continue
  case "$(basename "$ext")" in
    *Widget*) ents="$TMP/widget.plist" ;;
    *) ents="$TMP/share.plist" ;;
  esac
  codesign -f -s - --entitlements "$ents" "$ext"
done
find "$APP/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -exec codesign -f -s - {} \; 2>/dev/null || true
codesign -f -s - --entitlements "$TMP/app.plist" "$APP"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Info.plist")"
( cd "$OUT" && zip -qry "OpenCARWINGS-$VERSION.ipa" Payload )
rm -rf "$OUT/Payload" "$TMP"
echo "IPA: $OUT/OpenCARWINGS-$VERSION.ipa"
