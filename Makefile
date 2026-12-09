.PHONY: reset-db reset-sandbox-db reset-mock-db mock iphone clean-derived

# Path to the full Xcode toolchain (xcodebuild lives here). Falls back to
# whatever `xcode-select` points at. Override if Xcode is elsewhere:
#   make mock XCODE_DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer
XCODE_DEVELOPER_DIR ?= $(shell [ -d /Applications/Xcode.app/Contents/Developer ] && echo /Applications/Xcode.app/Contents/Developer || xcode-select -p)

# Prints the identifier of the sole connected iPhone, or nothing when there is
# not exactly one to choose from (so `make iphone` can fall back to asking).
# `devicectl`'s identifier is a CoreDevice UUID, not the UDID xcodebuild uses.
PICK_IPHONE = xcrun devicectl list devices --json-output - 2>/dev/null | python3 -c "import json,sys;d=json.load(sys.stdin).get('result',{}).get('devices',[]);i=[x['identifier'] for x in d if x.get('hardwareProperties',{}).get('platform')=='iOS' and x.get('connectionProperties',{}).get('tunnelState')!='unavailable'];print(i[0] if len(i)==1 else '')"

# This launches the sandboxed Debug build. On a Mac that has never run a
# sandboxed Cedar, its first launch moves every database, the real
# cedar.sqlite included, from ~/Library/Application Support/ into the sandbox
# container (docs/mac-distribution.md).
#
# Builds and launches the Cedar-Mock scheme, which seeds synthetic
# multi-currency (CAD + USD) demo data into the isolated cedar-mock.sqlite on
# first launch (MockDataSeeder). Safe to re-run: seeding is a no-op once that
# DB has data — use `make reset-mock-db` to wipe and reseed. The real
# cedar.sqlite is never touched.
#
# Scheme env vars only apply to Xcode's Run action, so the CLI launch sets
# CEDAR_PLAID_ENV/CEDAR_DEBUG_API explicitly. Runs in the foreground so the
# seeder summary + DebugServer URL print here; quit the app (Cmd+Q) to return.
mock:
	@command -v xcodegen >/dev/null 2>&1 || { echo "xcodegen not found. Install it: brew install xcodegen"; exit 1; }
	@echo "Regenerating Xcode project (new files + the Cedar-Mock scheme)…"
	@xcodegen generate >/dev/null
	@echo "Building Cedar-Mock (Debug)…"
	@DEVELOPER_DIR="$(XCODE_DEVELOPER_DIR)" xcodebuild -scheme Cedar-Mock -configuration Debug build -quiet
	@echo "Launching Cedar-Mock — seeds cedar-mock.sqlite if empty (Cmd+Q to return)…"
	@SETTINGS="$$(DEVELOPER_DIR="$(XCODE_DEVELOPER_DIR)" xcodebuild -scheme Cedar-Mock -configuration Debug -showBuildSettings 2>/dev/null)"; \
	  DIR="$$(printf '%s\n' "$$SETTINGS" | sed -n 's/^ *BUILT_PRODUCTS_DIR = //p' | head -1)"; \
	  APP="$$(printf '%s\n' "$$SETTINGS" | sed -n 's/^ *FULL_PRODUCT_NAME = //p' | head -1)"; \
	  BIN="$$DIR/$$APP/Contents/MacOS/Cedar"; \
	  if [ ! -x "$$BIN" ]; then echo "Could not locate built binary at $$BIN"; exit 1; fi; \
	  CEDAR_PLAID_ENV=mock CEDAR_DEBUG_API=1 "$$BIN"

# Where the sandboxed app (Xcode builds, TestFlight) keeps its databases. The
# unsigned DMG isn't sandboxed and still uses ~/Library/Application Support/.
# macOS guards this container: Terminal may need to be allowed to access data
# from other apps (or get Full Disk Access) before these targets can delete
# anything. See docs/mac-distribution.md.
CEDAR_DATA_DIR ?= $(HOME)/Library/Containers/com.oceanchen.Cedar/Data/Library/Application Support

# Removes cedar.sqlite (see CedarApp). Quit Cedar before running so the file
# is not open.
reset-db:
	@echo "Removing Cedar database (quit the app first if it is running)…"
	rm -f "$(CEDAR_DATA_DIR)/cedar.sqlite" \
	      "$(CEDAR_DATA_DIR)/cedar.sqlite-wal" \
	      "$(CEDAR_DATA_DIR)/cedar.sqlite-shm"
	@echo "Done. Run Cedar to create a new empty database."

# Removes the isolated sandbox database used by the Cedar-Sandbox scheme
# (CEDAR_PLAID_ENV=sandbox; see PlaidEnvironment). Leaves the real cedar.sqlite
# untouched. Quit Cedar before running so the file is not open.
reset-sandbox-db:
	@echo "Removing Cedar SANDBOX database (quit the app first if it is running)…"
	rm -f "$(CEDAR_DATA_DIR)/cedar-sandbox.sqlite" \
	      "$(CEDAR_DATA_DIR)/cedar-sandbox.sqlite-wal" \
	      "$(CEDAR_DATA_DIR)/cedar-sandbox.sqlite-shm"
	@echo "Purging sandbox Plaid access tokens from the Keychain (env-suffixed)…"
	@security dump-keychain "$(HOME)/Library/Keychains/login.keychain-db" 2>/dev/null \
	  | grep -oE 'cedar\.plaid\.token\.[0-9A-Fa-f-]+\.sandbox' | sort -u \
	  | while read -r acct; do \
	      security delete-generic-password -s com.oceanchen.Cedar.Plaid -a "$$acct" >/dev/null 2>&1 \
	        && echo "  removed $$acct"; \
	    done; true
	@echo "Done. Run the Cedar-Sandbox scheme to create a new empty sandbox database."

# Removes the isolated mock database used by the Cedar-Mock scheme
# (CEDAR_PLAID_ENV=mock; see PlaidEnvironment / MockDataSeeder). Leaves the real
# cedar.sqlite untouched. Run this then `make mock` to reseed fresh demo data.
# Quit Cedar before running so the file is not open.
reset-mock-db:
	@echo "Removing Cedar MOCK database (quit the app first if it is running)…"
	rm -f "$(CEDAR_DATA_DIR)/cedar-mock.sqlite" \
	      "$(CEDAR_DATA_DIR)/cedar-mock.sqlite-wal" \
	      "$(CEDAR_DATA_DIR)/cedar-mock.sqlite-shm"
	@echo "Done. Run \`make mock\` (or the Cedar-Mock scheme) to reseed demo data."

# Builds CedarMobile and installs it on a connected iPhone. Plug the phone in
# (or pair it over Wi-Fi in Xcode's Devices window) and unlock it first.
#
# Worth having as one command because a free personal team's provisioning
# profile expires after SEVEN DAYS — the app stops launching, and the only
# cure is rebuilding it. An enrolled Apple Developer Program account raises
# that to a year.
#
# Builds for `generic/platform=iOS` rather than a specific device: signing and
# the resulting binary are identical, and it avoids having to resolve the
# device's UDID (which is a different identifier from the CoreDevice UUID that
# `devicectl` wants for the install). -allowProvisioningUpdates lets Xcode mint
# or renew the profile without a trip through its UI.
#
# The device is auto-detected when exactly one iPhone is connected. Override
# for a specific one (identifier from `xcrun devicectl list devices`):
#   make iphone DEVICE=5F020A59-6E72-582B-84A4-ABB8B0B1AAB6
iphone:
	@command -v xcodegen >/dev/null 2>&1 || { echo "xcodegen not found. Install it: brew install xcodegen"; exit 1; }
	@echo "Regenerating Xcode project…"
	@xcodegen generate >/dev/null
	@echo "Building CedarMobile (Debug, device)…"
	@DEVELOPER_DIR="$(XCODE_DEVELOPER_DIR)" xcodebuild -scheme CedarMobile -configuration Debug \
	  -destination 'generic/platform=iOS' -allowProvisioningUpdates build -quiet
	@DEVICE="$(DEVICE)"; \
	  if [ -z "$$DEVICE" ]; then DEVICE="$$($(PICK_IPHONE))"; fi; \
	  if [ -z "$$DEVICE" ]; then \
	    echo "Could not pick an iPhone automatically. Connect exactly one, unlock it,"; \
	    echo "and make sure it is trusted — then retry, or name one explicitly:"; \
	    echo "  make iphone DEVICE=<identifier>"; \
	    xcrun devicectl list devices 2>/dev/null | sed 's/^/  /'; \
	    exit 1; \
	  fi; \
	  SETTINGS="$$(DEVELOPER_DIR="$(XCODE_DEVELOPER_DIR)" xcodebuild -scheme CedarMobile -configuration Debug \
	    -destination 'generic/platform=iOS' -showBuildSettings 2>/dev/null)"; \
	  DIR="$$(printf '%s\n' "$$SETTINGS" | sed -n 's/^ *BUILT_PRODUCTS_DIR = //p' | head -1)"; \
	  APP="$$(printf '%s\n' "$$SETTINGS" | sed -n 's/^ *FULL_PRODUCT_NAME = //p' | head -1)"; \
	  if [ ! -d "$$DIR/$$APP" ]; then echo "Could not locate built app at $$DIR/$$APP"; exit 1; fi; \
	  echo "Installing $$APP onto $$DEVICE…"; \
	  if ! xcrun devicectl device install app --device "$$DEVICE" "$$DIR/$$APP" >/dev/null 2>&1; then \
	    echo ""; \
	    echo "Install FAILED — the build is fine, the phone was not reachable."; \
	    echo "Unlock it, keep it plugged in (or paired over Wi-Fi in Xcode >"; \
	    echo "Window > Devices and Simulators), then run \`make iphone\` again."; \
	    exit 1; \
	  fi; \
	  echo "Installed."; \
	  echo "On a new certificate the phone also needs: Settings > General >"; \
	  echo "VPN & Device Management > Apple Development > Trust"

# Removes the repo-local build/ directory. Builds belong in the default
# DerivedData (~/Library/Developer/Xcode/DerivedData/Cedar-<hash>); a stray
# `xcodebuild -derivedDataPath build/DerivedData` once left a months-old build
# here that shadowed the real one and reintroduced a pre-rename crash when
# launched by accident. build/ is gitignored and fully regenerated, so this is
# safe. Run it if a launched build behaves like stale code.
clean-derived:
	@echo "Removing repo-local build/ (stale DerivedData foot-gun)…"
	rm -rf build
	@echo "Done. Builds land in ~/Library/Developer/Xcode/DerivedData/Cedar-<hash>."
