#!/bin/bash
# Waits until a simulator that has just started is done with its own work.   usage: settle.sh [seconds at most]
# In its first minutes a new simulator indexes and prepares so much that an app in it answers late, and a test that waits half a
# minute for a button fails. Calm means: three looks in a row, ten seconds apart, with less running or waiting than the Mac has cores.
MOST=${1:-600}; CORES=$(getconf _NPROCESSORS_ONLN); CALM=0; START=$SECONDS
while [ $((SECONDS - START)) -lt "$MOST" ]; do
  LOAD=$(uptime | sed 's/.*averages*: *//' | tr ',' ' ' | awk '{print $1}')
  if awk "BEGIN{exit !($LOAD < $CORES)}"; then CALM=$((CALM + 1)); else CALM=0; fi
  [ "$CALM" -ge 3 ] && { echo "Calm after $((SECONDS - START)) seconds (load $LOAD on $CORES cores)"; exit 0; }
  sleep 10
done
echo "::warning::The simulator was still busy after $MOST seconds (load $LOAD on $CORES cores). The tests start anyway."
