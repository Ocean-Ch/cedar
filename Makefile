.PHONY: reset-db reset-sandbox-db clean-derived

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
	@echo "Done. Run the Cedar-Sandbox scheme to create a new empty sandbox database."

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
