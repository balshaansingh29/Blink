#!/usr/bin/env bash
#
# Builds Blink with xcodebuild and FAILS if the compiler emits any
# warning (Swift 6 strict concurrency, deprecations, unused code, etc.).
#
#   ./build.sh            # Release build
#   ./build.sh Debug      # Debug build
#
# The app is ad-hoc signed ("Sign to Run Locally"), so no Apple Developer team is needed.
# Output: build/Build/Products/<Config>/Blink.app
#
set -euo pipefail

CONFIG="${1:-Release}"
cd "$(dirname "$0")"

LOG="build/xcodebuild-${CONFIG}.log"
mkdir -p build

echo "▸ xcodebuild ($CONFIG): Swift 6, strict concurrency, warnings treated as errors"
set +e
xcodebuild \
  -project Blink.xcodeproj \
  -scheme Blink \
  -configuration "$CONFIG" \
  -destination 'platform=macOS' \
  -derivedDataPath build \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES \
  GCC_TREAT_WARNINGS_AS_ERRORS=YES \
  SWIFT_STRICT_CONCURRENCY=complete \
  clean build 2>&1 | tee "$LOG"
STATUS=${PIPESTATUS[0]}
set -e

# Count compiler diagnostics from our own sources (ignores xcodebuild's own
# tool chatter, e.g. "appintentsmetadataprocessor" notes).
WARNINGS=$(grep -E "^/.*\.swift:[0-9]+:[0-9]+: warning:" "$LOG" | sort -u | wc -l | tr -d ' ')
ERRORS=$(grep -E "^/.*\.swift:[0-9]+:[0-9]+: error:" "$LOG" | sort -u | wc -l | tr -d ' ')

echo
echo "────────────────────────────────────────"
echo " xcodebuild exit status : $STATUS"
echo " Swift compiler errors  : $ERRORS"
echo " Swift compiler warnings: $WARNINGS"
echo "────────────────────────────────────────"

if [[ "$STATUS" -ne 0 || "$ERRORS" -ne 0 || "$WARNINGS" -ne 0 ]]; then
  grep -E "^/.*\.swift:[0-9]+:[0-9]+: (warning|error):" "$LOG" | sort -u || true
  echo "✗ Build is not clean. Full log: $LOG"
  exit 1
fi

echo "✓ Clean build: build/Build/Products/$CONFIG/Blink.app"
