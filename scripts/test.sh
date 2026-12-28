#!/usr/bin/env bash
# Keeper test runner. Hard timeout: a hung test host must fail, never hang forever.
# Root cause of the Dec 28 hang: libonnxruntime was not embedded, dyld opened it
# from the source tree on an external volume and blocked. It is now embedded in
# Keeper.app/Contents/Frameworks; this script also keeps derived data internal.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="${KEEPER_DERIVED:-/tmp/keeper-derived}"
TIMEOUT="${KEEPER_TEST_TIMEOUT:-600}"
LOG="${KEEPER_TEST_LOG:-/tmp/keeper-test.log}"

# Source guards live here, not in XCTest: the test host cannot open the source
# tree on an external volume (TCC blocks the open and the runner hangs).
if grep -R -E "NSSound|AVAudioPlayer|AudioServicesPlaySystemSound|playSound|SKAction\.playSoundFileNamed" "$ROOT/app/Keeper" --include='*.swift' >/dev/null; then
  echo "FAIL: sound API found in app source" >&2; exit 1
fi
for f in SystemSnapshotCapture.swift SystemSnapshotService.swift Store/SystemSnapshot.swift; do
  if grep -E "Process\(|NSTask|/usr/bin/top|/usr/bin/ps|/bin/df|shellOut|URLSession|NWConnection|Socket|CFNetwork" "$ROOT/app/Keeper/$f" >/dev/null; then
    echo "FAIL: banned token in $f" >&2; exit 1
  fi
done
echo "Source guards pass"

xcodebuild -project "$ROOT/app/Keeper.xcodeproj" -scheme Keeper \
  -destination 'platform=macOS' -derivedDataPath "$DERIVED" \
  -parallel-testing-enabled NO test >"$LOG" 2>&1 &
PID=$!
SECONDS=0
while kill -0 "$PID" 2>/dev/null; do
  if [ "$SECONDS" -ge "$TIMEOUT" ]; then
    echo "FAIL: test runner hung over ${TIMEOUT}s, killing. Log: $LOG" >&2
    kill "$PID" 2>/dev/null
    sleep 2
    pkill -f "$DERIVED/Build/Products/Debug/Keeper.app/Contents/MacOS/Keeper" 2>/dev/null
    tail -n 40 "$LOG" >&2
    exit 124
  fi
  sleep 5
done
wait "$PID"
STATUS=$?
grep -E "Test Suite 'All tests'|Executed [0-9]+ tests|TEST (SUCCEEDED|FAILED)|\*\* TEST" "$LOG" | tail -n 10
exit "$STATUS"
