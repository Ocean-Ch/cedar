#!/usr/bin/env bash
# Archives the iPhone app (CedarMobile, Release) and uploads it to App Store
# Connect, where it shows up in TestFlight after Apple finishes processing
# (usually 5–30 minutes). Internal testers — you, and anyone on the team in
# App Store Connect — can install it straight away from the TestFlight app.
#
#   ASC_KEY_ID=XXXXXXXXXX ASC_ISSUER_ID=xxxxxxxx-… scripts/upload-testflight.sh
#
# Signing and upload use an App Store Connect API key, not the Apple ID in
# Xcode, so it runs headless. Create one under Users and Access → Integrations
# → App Store Connect API (App Manager or Admin), and keep the .p8 where
# Apple's tools look for it:
#   ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8
# (or point ASC_KEY_PATH at it).
#
# Inputs (environment):
#   ASC_KEY_ID, ASC_ISSUER_ID   Required. The API key's ID and its issuer ID.
#   ASC_KEY_PATH                Optional. Defaults to the path above.
#   VERSION                     Marketing version (default: project.yml's).
#   BUILD_NUMBER                Default: a UTC timestamp, YYYYMMDD.HHMM, so
#                               every upload is higher than the last.
#   TEAM_ID                     Apple team (default: BL28B363Z5).
set -euo pipefail

cd "$(dirname "$0")/.."

: "${ASC_KEY_ID:?Set ASC_KEY_ID to the App Store Connect API key ID}"
: "${ASC_ISSUER_ID:?Set ASC_ISSUER_ID to the issuer ID shown above the API keys}"
ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
TEAM_ID="${TEAM_ID:-BL28B363Z5}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d.%H%M)}"
OUT_DIR="${OUT_DIR:-build/testflight}"

[[ -f "$ASC_KEY_PATH" ]] || { echo "error: no API key at $ASC_KEY_PATH" >&2; exit 1; }

log() { printf '\n==> %s\n' "$*"; }

AUTH=(
  -allowProvisioningUpdates
  -authenticationKeyPath "$ASC_KEY_PATH"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"
)

VERSION_SETTINGS=(CURRENT_PROJECT_VERSION="$BUILD_NUMBER")
if [[ -n "${VERSION:-}" ]]; then
  VERSION_SETTINGS+=(MARKETING_VERSION="$VERSION")
fi

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"
ARCHIVE="$OUT_DIR/CedarMobile.xcarchive"

log "Generating the Xcode project"
xcodegen generate --quiet

log "Archiving CedarMobile (build $BUILD_NUMBER)"
xcodebuild archive \
  -project Cedar.xcodeproj \
  -scheme CedarMobile \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  "${VERSION_SETTINGS[@]}" \
  "${AUTH[@]}" \
  -quiet

# destination=upload sends the exported build straight to App Store Connect.
cat > "$OUT_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>${TEAM_ID}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

log "Uploading to App Store Connect"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$OUT_DIR/ExportOptions.plist" \
  -exportPath "$OUT_DIR/export" \
  "${AUTH[@]}"

log "Uploaded build $BUILD_NUMBER. It appears in TestFlight once Apple finishes processing it."
