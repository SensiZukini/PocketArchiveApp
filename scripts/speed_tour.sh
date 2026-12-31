#!/bin/bash
# The app going through its pages by itself, with a picture of each (PocketArchive/App/SpeedTour.swift): once with the small demo
# catalog, once with a catalog of full size and as large a collection. Prints how long the main thread was busy on each page.
#   usage: speed_tour.sh <simulator udid> <PocketArchive.app> <demo catalog> <full-size catalog> <folder for pictures>
UDID=$1; APP=$2; SMALL=$3; LARGE=$4; SHOTS=$5
ID=app.pocketarchive.ios
mkdir -p "$SHOTS"; STATUS=0; STILLS=0
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
# What the app was doing while nothing happened, and what the process that draws for it was. At most six times.
still() {   # <name> <pid>
  [ "$STILLS" -lt 6 ] || return; STILLS=$((STILLS + 1))
  local to="$SHOTS/still-$STILLS-$1" other
  echo "::warning::The speed tour ($1) stood still. What the app was doing is in ${to##*/}.txt."
  sudo sample "$2" 4 -mayDie -file "$to.txt" > /dev/null 2>&1
  other=$(pgrep -x backboardd | head -1); [ -n "$other" ] && sudo sample "$other" 4 -mayDie -file "$to-screen.txt" > /dev/null 2>&1
  sudo chmod a+r "$to"*.txt
  { uptime; sysctl vm.swapusage; ps -Aro %cpu,rss,comm | head -12; } > "$to-mac.txt"
  head -7 "$to-mac.txt"
}
xcrun simctl install "$UDID" "$APP" || exit 1

# go <name> <catalog> <seconds at most> <option...>: starts the app and waits for the word "done" in what it writes down.
go() {
  local name=$1 catalog=$2 most=$3 log="/tmp/speed-$1.txt" seen=0 n pid end last=0 since=$SECONDS gone="" ask; shift 3
  rm -f "$log" "$log".*
  pid=$(xcrun simctl launch "$UDID" $ID -demoCatalog "$catalog" -keepData -speedTour "$log" "$@" | awk '{print $2}')
  end=$((SECONDS + most))
  while [ "$SECONDS" -lt "$end" ]; do
    n=$(cat "$log" 2>/dev/null | wc -l | tr -d ' ')
    if [ "$n" != "$last" ]; then last=$n; since=$SECONDS; fi
    if [ $((SECONDS - since)) -ge 25 ] && [ "$name" != fill ]; then still "$name" "$pid"; since=$SECONDS; fi
    ask=$(tail -1 "$log" 2>/dev/null | sed -n 's/^watch //p')
    if [ -n "$ask" ] && [ ! -e "$log.$ask" ]; then   # the app waits for this file before it goes on
      ( sleep 2; touch "$log.$ask" ) &
      sudo sample "$pid" 12 -mayDie -file "$SHOTS/$name-busy-$ask.txt" > /dev/null 2>&1
      sudo chmod a+r "$SHOTS/$name-busy-$ask.txt"; touch "$log.$ask"; since=$SECONDS
      continue
    fi
    if [ "$n" -gt "$seen" ] && [ "$name" != fill ]; then
      seen=$n
      limit 20 xcrun simctl io "$UDID" screenshot "$SHOTS/$name-$(printf %03d "$n").png" > /dev/null 2>&1
      MEMORY=$(($(ps -o rss= -p "$pid" 2>/dev/null || echo 0) / 1024)); [ "$MEMORY" -gt "${PEAK:-0}" ] && PEAK=$MEMORY
    fi
    tail -1 "$log" 2>/dev/null | grep -q '^done' && break
    kill -0 "$pid" 2>/dev/null || { gone=yes; break; }
    sleep 0.2
  done
  xcrun simctl terminate "$UDID" $ID > /dev/null 2>&1
  tail -1 "$log" 2>/dev/null | grep -q '^done' && return 0
  echo "::error::The speed tour ($name) didn't get to its end."; tail -3 "$log" 2>/dev/null
  [ -z "$gone" ] || python3 "$(dirname "$0")/crash_reports.py" "$SHOTS" 5
  STATUS=1; return 1
}
tour() {   # <name> <catalog> <option...>
  PEAK=0
  # The first start fills the app's store, the second one finds it as a phone does.
  go fill "$2" 240 -resetData -demoCollection "${@:3}" && go "$1" "$2" 600
  sed "s/^/SPEED $1 | /" "/tmp/speed-$1.txt"; echo "SPEED $1 | at most $PEAK MB of memory"
  ! grep -q "TOO WIDE" "/tmp/speed-$1.txt" || { echo "::error::The speed tour ($1) found pages wider than the screen."; STATUS=1; }
}
tour small "$SMALL"
tour large "$LARGE" -demoPile
exit $STATUS
