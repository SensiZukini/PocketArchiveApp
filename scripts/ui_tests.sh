#!/bin/bash
# Runs tests in a simulator with xcodebuild.   usage: ui_tests.sh <simulator udid> <result bundle> <log> [xcodebuild option...]
# Now and then a simulator hangs on a hosted Mac, and xcodebuild waits for it for ever without beginning a single test. When no
# test has begun after ten minutes, the simulator is started afresh and the same tests run, once more. They also run once more when
# Xcode gives up before the first test, because a busy simulator didn't answer it in time. Tests that have begun are
# never cut short and never repeated, so a failure stays a failure. KEEP_APP=1 leaves the installed app and its files as they are.
# STANDSTILLS=<folder> keeps there what the app is doing whenever a test has had nothing to report for 45 seconds. When tests fail,
# the app's crash reports are kept there too, and shown.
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

# An app that stands still leaves no trace of its own: no crash report, only a test that waits. At most eight pictures a run.
watch_app() {
  local n=0 size last="" since=$SECONDS pid file
  mkdir -p "$STANDSTILLS"
  while [ "$n" -lt 8 ]; do
    sleep 5
    size=$(wc -c < "$LOG")
    if [ "$size" != "$last" ]; then last=$size; since=$SECONDS; continue; fi
    [ $((SECONDS - since)) -ge 45 ] && grep "Test Case" "$LOG" | tail -1 | grep -q "started" || continue
    pid=$(pgrep -f 'PocketArchive\.app/PocketArchive' | head -1); [ -n "$pid" ] || continue
    n=$((n + 1)); file=$STANDSTILLS/standstill-$(date +%H%M%S).txt; since=$SECONDS
    sudo sample "$pid" 5 -mayDie -file "$file" > /dev/null 2>&1
    sudo chmod a+r "$file"
    { uptime; sysctl vm.swapusage; ps -Aro %cpu,rss,comm | head -12; } > "${file%.txt}-mac.txt"
    echo "::warning::A test had nothing to report for 45 seconds. What the app was doing is in ${file##*/}."
    last=""
  done
}

[ -z "$STANDSTILLS" ] || { watch_app & WATCH=$!; }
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
elif ! begun && tail -c "+$FROM" "$LOG" | grep -q "failed to initialize for UI testing"; then
  echo "::warning::The simulator didn't answer Xcode in time, so no test has begun. Trying once more."
  kill "$SHOW" 2>/dev/null; wait "$TESTS" "$SHOW" 2>/dev/null
  run "$@"
fi
wait "$TESTS"; STATUS=$?
sleep 1; kill "$SHOW" $WATCH 2>/dev/null
[ "$STATUS" = 0 ] || python3 "$(dirname "$0")/crash_reports.py" "${STANDSTILLS:-.}" $((SECONDS / 60 + 1))
exit "$STATUS"
