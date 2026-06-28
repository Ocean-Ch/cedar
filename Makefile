.PHONY: reset-db reset-sandbox-db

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
