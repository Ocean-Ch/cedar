#!/usr/bin/env bash
# Builds the distributable macOS Cedar.app and packages it as a DMG.
#
# Used by .github/workflows/release.yml, and runnable locally as a dry run:
#
#   xcodegen generate && scripts/build-release.sh
#
# With no signing variables set it produces an ad-hoc signed ("unsigned") app:
# it runs, but Gatekeeper makes the user approve it once in System Settings.
# It is not sandboxed and can't use ledger sync. Set the variables below to
# get a Developer ID signed, notarized build, which is sandboxed like the
# TestFlight one. TestFlight is the main Mac channel: docs/mac-distribution.md.
#
# Inputs (environment):
#   VERSION                 Marketing version, e.g. 1.2.0 (default: 0.0.0-dev)
#   BUILD_NUMBER            CFBundleVersion (default: 1)
#   OUT_DIR                 Output folder (default: build/release)
#   TEAM_ID                 Apple team (default: BL28B363Z5)
#
#   Developer ID signing — all three, or none:
#   SIGN_IDENTITY           e.g. "Developer ID Application" (must be in a keychain)
#   PROVISIONING_PROFILE_UUID  UUID of an installed Developer ID profile for
#                           com.oceanchen.Cedar. Needed because the app declares
#                           keychain-access-groups, a restricted entitlement.
#   SIGN_KEYCHAIN           Optional keychain path holding SIGN_IDENTITY.
#
#   Notarization — needs signing, plus one of:
#   NOTARY_KEY_PATH, NOTARY_KEY_ID, NOTARY_ISSUER_ID   (App Store Connect API key)
#   APPLE_ID, APPLE_APP_PASSWORD                       (Apple ID + app-specific password)
#
# Outputs, in OUT_DIR:
#   Cedar-<VERSION>.dmg
#   signing-status          one line: unsigned | signed | notarized
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.0.0-dev}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
OUT_DIR="${OUT_DIR:-build/release}"
TEAM_ID="${TEAM_ID:-BL28B363Z5}"
SCHEME="Cedar (Release)"
BUNDLE_ID="com.oceanchen.Cedar"

WORK="$OUT_DIR/work"
ARCHIVE="$WORK/Cedar.xcarchive"
APP="$WORK/Cedar.app"
DMG="$OUT_DIR/Cedar-$VERSION.dmg"

rm -rf "$OUT_DIR"
mkdir -p "$WORK"

log() { printf '\n==> %s\n' "$*"; }

# Runs xcodebuild with its (long) output in a log file; on failure, shows the
# errors and the tail instead of thousands of lines of compile commands.
xcb() {
  local logfile="$1"; shift
  if ! xcodebuild "$@" > "$logfile" 2>&1; then
    grep -E 'error:' "$logfile" | head -40 >&2 || true
    tail -30 "$logfile" >&2
    exit 1
  fi
  grep -E '^\*\* ' "$logfile" || true
}

if [[ ! -d Cedar.xcodeproj ]]; then
  echo "Cedar.xcodeproj is missing — run 'xcodegen generate' first." >&2
  exit 1
fi

SIGNED=0
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  if [[ -z "${PROVISIONING_PROFILE_UUID:-}" ]]; then
    echo "SIGN_IDENTITY is set but PROVISIONING_PROFILE_UUID is not." >&2
    exit 1
  fi
  SIGNED=1
fi

NOTARY_ARGS=()
if [[ -n "${NOTARY_KEY_PATH:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]]; then
  NOTARY_ARGS=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_APP_PASSWORD:-}" ]]; then
  NOTARY_ARGS=(--apple-id "$APPLE_ID" --password "$APPLE_APP_PASSWORD" --team-id "$TEAM_ID")
fi

COMMON_SETTINGS=(
  # CFBundleShortVersionString must be numeric: 1.2.0-beta.1 ships as 1.2.0.
  MARKETING_VERSION="${VERSION%%-*}"
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER"
)

# MARK: - Archive

if (( SIGNED )); then
  log "Archiving $SCHEME $VERSION ($BUILD_NUMBER), Developer ID signed"
  SIGN_FLAGS="--timestamp"
  [[ -n "${SIGN_KEYCHAIN:-}" ]] && SIGN_FLAGS="$SIGN_FLAGS --keychain $SIGN_KEYCHAIN"
  xcb "$WORK/archive.log" archive \
    -project Cedar.xcodeproj \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$ARCHIVE" \
    "${COMMON_SETTINGS[@]}" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
    PROVISIONING_PROFILE_SPECIFIER="$PROVISIONING_PROFILE_UUID" \
    ENABLE_HARDENED_RUNTIME=YES \
    OTHER_CODE_SIGN_FLAGS="$SIGN_FLAGS"

  log "Exporting for Developer ID distribution"
  cat > "$WORK/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
  <key>provisioningProfiles</key>
  <dict>
    <key>$BUNDLE_ID</key><string>$PROVISIONING_PROFILE_UUID</string>
  </dict>
</dict>
</plist>
PLIST
  xcb "$WORK/export.log" -exportArchive \
    -archivePath "$ARCHIVE" \
    -exportOptionsPlist "$WORK/ExportOptions.plist" \
    -exportPath "$WORK/export"
  mv "$WORK/export/Cedar.app" "$APP"
else
  log "Archiving $SCHEME $VERSION ($BUILD_NUMBER), unsigned (ad-hoc)"
  # Ad-hoc signature, no team, and no entitlements: keychain-access-groups is
  # restricted and an ad-hoc app claiming it is killed at launch. Without it
  # PlaidKeychainService falls back to the login keychain, so bank sync still
  # works — the keys just stay on this Mac instead of syncing via iCloud.
  #
  # Dropping the entitlements also drops the App Sandbox, on purpose. This
  # build keeps its data in ~/Library/Application Support/ as before, while
  # TestFlight and Xcode builds use the sandbox container. A sandboxed ad-hoc
  # build would share that container, and macOS guards a container once a
  # team-signed build has opened it: switching between the two signatures
  # stalls on a consent prompt. See docs/mac-distribution.md.
  xcb "$WORK/archive.log" archive \
    -project Cedar.xcodeproj \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$ARCHIVE" \
    "${COMMON_SETTINGS[@]}" \
    DEVELOPMENT_TEAM="" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGN_ENTITLEMENTS="" \
    PROVISIONING_PROFILE_SPECIFIER=""
  ditto "$ARCHIVE/Products/Applications/Cedar.app" "$APP"
fi

# MARK: - Release-safety checks
# A shipped build must not contain the loopback debug API, the mock seeder, or
# the sandbox/mock environment switch — all are `#if DEBUG`. The strings below
# only exist inside that code, so finding one means it leaked into Release.

log "Checking the binary for debug-only code"
BIN="$APP/Contents/MacOS/Cedar"
for marker in CEDAR_DEBUG_API CEDAR_PLAID_ENV /db/query; do
  if strings -a "$BIN" | grep -qF -- "$marker"; then
    echo "Release binary contains debug-only code (found '$marker')." >&2
    exit 1
  fi
done
codesign --verify --deep --strict "$APP"
lipo -archs "$BIN"

# MARK: - Notarize the app, then staple it so it opens offline too

STATUS=unsigned
(( SIGNED )) && STATUS=signed

notarize() {
  local file="$1" result="$WORK/notary-$(basename "$1").json"
  xcrun notarytool submit "$file" "${NOTARY_ARGS[@]}" --wait --output-format json > "$result" || true
  local status id
  status="$(plutil -extract status raw -o - "$result" 2>/dev/null || echo unknown)"
  id="$(plutil -extract id raw -o - "$result" 2>/dev/null || echo '')"
  echo "Notarization of $(basename "$file"): $status"
  if [[ "$status" != "Accepted" ]]; then
    cat "$result" >&2
    [[ -n "$id" ]] && xcrun notarytool log "$id" "${NOTARY_ARGS[@]}" >&2 || true
    return 1
  fi
}

if (( SIGNED )) && (( ${#NOTARY_ARGS[@]} )); then
  log "Notarizing Cedar.app"
  ditto -c -k --keepParent "$APP" "$WORK/Cedar.zip"
  notarize "$WORK/Cedar.zip"
  xcrun stapler staple "$APP"
fi

# MARK: - DMG: the app next to an Applications shortcut, ready to drag

log "Building $DMG"
STAGE="$WORK/dmg"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Cedar.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Cedar" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null

if (( SIGNED )); then
  KC_ARGS=()
  [[ -n "${SIGN_KEYCHAIN:-}" ]] && KC_ARGS=(--keychain "$SIGN_KEYCHAIN")
  codesign --sign "$SIGN_IDENTITY" --timestamp ${KC_ARGS[@]+"${KC_ARGS[@]}"} "$DMG"
  if (( ${#NOTARY_ARGS[@]} )); then
    log "Notarizing the DMG"
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    STATUS=notarized
  fi
fi

echo "$STATUS" > "$OUT_DIR/signing-status"
log "Done: $DMG ($STATUS)"
