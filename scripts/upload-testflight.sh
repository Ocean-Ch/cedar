#!/usr/bin/env bash
# Archives Cedar for iPhone (CedarMobile) and for Mac (Cedar), Release, and
# uploads both to App Store Connect, where they show up in TestFlight after
# Apple finishes processing (usually 5–30 minutes). Internal testers — you,
# and anyone on the team in App Store Connect — can install them straight away
# from the TestFlight app, on the phone and on the Mac.
#
#   ASC_KEY_ID=XXXXXXXXXX ASC_ISSUER_ID=xxxxxxxx-… scripts/upload-testflight.sh
#   PLATFORM=macos ASC_KEY_ID=… ASC_ISSUER_ID=… scripts/upload-testflight.sh
#
# Both apps share the bundle id com.oceanchen.Cedar, so they are one app
# record in App Store Connect with an iOS and a macOS platform. The Mac build
# is sandboxed (TestFlight requires it); see docs/mac-distribution.md.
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
#   PLATFORM                    ios, macos or both (default: both). With both,
#                               the iPhone build goes first.
#   ASC_KEY_PATH                Optional. Defaults to the path above.
#   VERSION                     Marketing version (default: project.yml's).
#   BUILD_NUMBER                Default: a UTC timestamp, YYYYMMDD.HHMM, so
#                               every upload is higher than the last. Both
#                               platforms get the same one.
#   TEAM_ID                     Apple team (default: BL28B363Z5).
set -euo pipefail

cd "$(dirname "$0")/.."

: "${ASC_KEY_ID:?Set ASC_KEY_ID to the App Store Connect API key ID}"
: "${ASC_ISSUER_ID:?Set ASC_ISSUER_ID to the issuer ID shown above the API keys}"
ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
TEAM_ID="${TEAM_ID:-BL28B363Z5}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d.%H%M)}"
OUT_DIR="${OUT_DIR:-build/testflight}"
PLATFORM="${PLATFORM:-both}"

case "$PLATFORM" in
  ios) PLATFORMS=(ios) ;;
  macos) PLATFORMS=(macos) ;;
  both) PLATFORMS=(ios macos) ;;
  *) echo "error: PLATFORM must be ios, macos or both (got '$PLATFORM')" >&2; exit 1 ;;
esac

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

log "Generating the Xcode project"
xcodegen generate --quiet

# destination=upload sends the exported build straight to App Store Connect.
# app-store-connect is the export method for both platforms; for the Mac it
# produces a signed installer package, which is what App Store Connect takes.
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

# archive_and_upload <scheme> <destination> <archive name>
archive_and_upload() {
  local scheme="$1" destination="$2" name="$3"
  local archive="$OUT_DIR/$name.xcarchive"

  log "Archiving $scheme (build $BUILD_NUMBER)"
  xcodebuild archive \
    -project Cedar.xcodeproj \
    -scheme "$scheme" \
    -configuration Release \
    -destination "$destination" \
    -archivePath "$archive" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    "${VERSION_SETTINGS[@]}" \
    "${AUTH[@]}" \
    -quiet

  log "Uploading $name to App Store Connect"
  xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportOptionsPlist "$OUT_DIR/ExportOptions.plist" \
    -exportPath "$OUT_DIR/export-$name" \
    "${AUTH[@]}"
}

for platform in "${PLATFORMS[@]}"; do
  case "$platform" in
    ios)
      archive_and_upload CedarMobile 'generic/platform=iOS' CedarMobile
      ;;
    macos)
      # "Cedar (Release)" is the scheme whose every action builds Release; the
      # archive is sandboxed with Config/Cedar-macOS.entitlements. The first
      # Mac upload also makes -allowProvisioningUpdates create the Mac App
      # Store provisioning profile for com.oceanchen.Cedar.
      archive_and_upload "Cedar (Release)" 'generic/platform=macOS' Cedar-macOS
      ;;
  esac
done

log "Uploaded build $BUILD_NUMBER (${PLATFORMS[*]}). It appears in TestFlight once Apple finishes processing it."
