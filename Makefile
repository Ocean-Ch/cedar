.PHONY: reset-db

# Removes ~/Library/Application Support/cedar.sqlite (see CedarApp).
# Quit Cedar before running so the file is not open.
reset-db:
	@echo "Removing Cedar database (quit the app first if it is running)…"
	rm -f "$(HOME)/Library/Application Support/cedar.sqlite"
	@echo "Done. Run Cedar to create a new empty database."
