#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: xcodebuild not found. Install Xcode command line tools."
  exit 1
fi

if ! command -v xcode-build-server >/dev/null 2>&1; then
  echo "error: xcode-build-server not found. Install with: brew install xcode-build-server"
  exit 1
fi

PROJECT_PATH="${1:-BudgetApp.xcodeproj}"
SCHEME="${2:-BudgetApp}"
CONFIGURATION="${3:-Debug}"
DESTINATION="${4:-platform=macOS}"

if [[ ! -d "$PROJECT_PATH" ]]; then
  echo "error: project not found at '$PROJECT_PATH'"
  echo "usage: $0 [project.xcodeproj] [scheme] [configuration] [destination]"
  exit 1
fi

echo "==> Building $PROJECT_PATH (scheme: $SCHEME, config: $CONFIGURATION)"
BUILD_LOG="$(mktemp -t budgetapp-xcodebuild.XXXXXX.log)"
cleanup() {
  rm -f "$BUILD_LOG"
}
trap cleanup EXIT

xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination "$DESTINATION" \
  build >"$BUILD_LOG" 2>&1

echo "==> Parsing build log into .compile / buildServer.json"
xcode-build-server parse "$BUILD_LOG" -v

echo "==> Done"
echo "Generated:"
echo "  - $ROOT_DIR/.compile"
echo "  - $ROOT_DIR/buildServer.json"
echo ""
echo "Next in Cursor:"
echo "  1) Developer: Reload Window"
echo "  2) (Optional) Swift: Restart SourceKit-LSP"
