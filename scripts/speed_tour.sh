#!/bin/bash
# The app going through its pages by itself, with a picture of each (PocketArchive/App/SpeedTour.swift): once with the small demo
# catalog, once with a catalog of full size and as large a collection. Prints how long the main thread was busy on each page.
#   usage: speed_tour.sh <simulator udid> <PocketArchive.app> <demo catalog> <full-size catalog> <folder for pictures>
UDID=$1; APP=$2; SMALL=$3; LARGE=$4; SHOTS=$5
ID=app.pocketarchive.ios
mkdir -p "$SHOTS"; STATUS=0
xcrun simctl install "$UDID" "$APP" || exit 1

# go <name> <catalog> <seconds at most> <option...>: starts the app and waits for the word "done" in what it writes down.
go() {
  local name=$1 catalog=$2 most=$3 log="/tmp/speed-$1.txt" seen=0 n pid end; shift 3
  rm -f "$log"
  pid=$(xcrun simctl launch "$UDID" $ID -demoCatalog "$catalog" -keepData -speedTour "$log" "$@" | awk '{print $2}')
  end=$((SECONDS + most))
  while [ "$SECONDS" -lt "$end" ]; do
    n=$(cat "$log" 2>/dev/null | wc -l | tr -d ' ')
    if [ "$n" -gt "$seen" ] && [ "$name" != fill ]; then
      seen=$n
      xcrun simctl io "$UDID" screenshot "$SHOTS/$name-$(printf %03d "$n").png" > /dev/null 2>&1
      MEMORY=$(($(ps -o rss= -p "$pid" 2>/dev/null || echo 0) / 1024)); [ "$MEMORY" -gt "${PEAK:-0}" ] && PEAK=$MEMORY
    fi
    tail -1 "$log" 2>/dev/null | grep -q '^done' && break
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.2
  done
  xcrun simctl terminate "$UDID" $ID > /dev/null 2>&1
  tail -1 "$log" 2>/dev/null | grep -q '^done' && return 0
  echo "::error::The speed tour ($name) didn't get to its end."; tail -3 "$log" 2>/dev/null
  STATUS=1; return 1
}
tour() {   # <name> <catalog> <option...>
  PEAK=0
  # The first start fills the app's store, the second one finds it as a phone does.
  go fill "$2" 240 -resetData -demoCollection "${@:3}" && go "$1" "$2" 600
  sed "s/^/SPEED $1 | /" "/tmp/speed-$1.txt"; echo "SPEED $1 | at most $PEAK MB of memory"
}
tour small "$SMALL"
tour large "$LARGE" -demoPile
exit $STATUS
