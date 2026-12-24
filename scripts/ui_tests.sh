#!/bin/bash
# Runs tests in a simulator with xcodebuild.   usage: ui_tests.sh <simulator udid> <result bundle> <log> [xcodebuild option...]
# Now and then a simulator hangs on a hosted Mac, and xcodebuild waits for it for ever without beginning a single test. When no
# test has begun after ten minutes, the simulator is started afresh and the same tests run, once more. Tests that have begun are
# never cut short and never repeated, so a failure stays a failure. KEEP_APP=1 leaves the installed app and its files as they are.
UDID=$1; RESULT=$2; LOG=$3; shift 3
WAIT=${WAIT:-600}
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }   # macOS has no timeout command
touch "$LOG"

run() {
  FROM=$(($(wc -c < "$LOG") + 1))
  rm -rf "$RESULT"
  [ -n "$KEEP_APP" ] || limit 90 xcrun simctl uninstall "$UDID" app.pocketarchive.ios >> "$LOG" 2>&1
  xcodebuild test-without-building -project PocketArchive.xcodeproj -scheme PocketArchive \
    -destination "id=$UDID" -derivedDataPath build -resultBundlePath "$RESULT" "$@" >> "$LOG" 2>&1 &
  TESTS=$!
  tail -c "+$FROM" -f "$LOG" & SHOW=$!
}
begun() { [ "$(tail -c "+$FROM" "$LOG" | grep -c "Test Case .* started")" -gt 0 ]; }

run "$@"
END=$((SECONDS + WAIT))
while ! begun && kill -0 "$TESTS" 2>/dev/null && [ "$SECONDS" -lt "$END" ]; do sleep 5; done
if ! begun && kill -0 "$TESTS" 2>/dev/null; then
  echo "::warning::No test has begun after $((WAIT / 60)) minutes. Starting the simulator afresh."
  kill -9 "$TESTS" "$SHOW" 2>/dev/null; wait "$TESTS" "$SHOW" 2>/dev/null
  limit 60 xcrun simctl shutdown all
  sudo pkill -9 -f CoreSimulator; sleep 5   # its service comes back by itself
  [ -n "$KEEP_APP" ] || limit 120 xcrun simctl erase "$UDID"
  limit 120 xcrun simctl boot "$UDID"
  limit 600 xcrun simctl bootstatus "$UDID" -b
  run "$@"
fi
wait "$TESTS"; STATUS=$?
sleep 1; kill "$SHOW" 2>/dev/null
exit "$STATUS"
