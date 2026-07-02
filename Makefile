.PHONY: reset-db reset-sandbox-db reset-mock-db mock clean-derived

# Path to the full Xcode toolchain (xcodebuild lives here). Falls back to
# whatever `xcode-select` points at. Override if Xcode is elsewhere:
#   make mock XCODE_DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer
XCODE_DEVELOPER_DIR ?= $(shell [ -d /Applications/Xcode.app/Contents/Developer ] && echo /Applications/Xcode.app/Contents/Developer || xcode-select -p)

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

# Removes ~/Library/Application Support/cedar.sqlite (see CedarApp).
# Quit Cedar before running so the file is not open.
reset-db:
	@echo "Removing Cedar database (quit the app first if it is running)…"
	rm -f "$(HOME)/Library/Application Support/cedar.sqlite"
	@echo "Done. Run Cedar to create a new empty database."

# Removes the isolated sandbox database used by the Cedar-Sandbox scheme
# (CEDAR_PLAID_ENV=sandbox; see PlaidEnvironment). Leaves the real cedar.sqlite
# untouched. Quit Cedar before running so the file is not open.
reset-sandbox-db:
	@echo "Removing Cedar SANDBOX database (quit the app first if it is running)…"
	rm -f "$(HOME)/Library/Application Support/cedar-sandbox.sqlite" \
	      "$(HOME)/Library/Application Support/cedar-sandbox.sqlite-wal" \
	      "$(HOME)/Library/Application Support/cedar-sandbox.sqlite-shm"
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
	rm -f "$(HOME)/Library/Application Support/cedar-mock.sqlite" \
	      "$(HOME)/Library/Application Support/cedar-mock.sqlite-wal" \
	      "$(HOME)/Library/Application Support/cedar-mock.sqlite-shm"
	@echo "Done. Run \`make mock\` (or the Cedar-Mock scheme) to reseed demo data."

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
