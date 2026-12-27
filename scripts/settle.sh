#!/bin/bash
# Waits until a simulator that has just started is done with its own work.   usage: settle.sh [seconds at most]
# In its first minutes a new simulator indexes and prepares so much that an app in it answers late, and a test that waits half a
# minute for a button fails. Calm means: three looks in a row, ten seconds apart, with less running or waiting than the Mac has cores.
# GitHub's Macs may never get that calm (load 25 and 102 on 4 cores after ten minutes), so usually the limit ends the wait. Every
# group of tests pays for it: keep it short. The load is printed, to judge the limit by.
MOST=${1:-240}; CORES=$(getconf _NPROCESSORS_ONLN); CALM=0; START=$SECONDS
while [ $((SECONDS - START)) -lt "$MOST" ]; do
  LOAD=$(uptime | sed 's/.*averages*: *//' | tr ',' ' ' | awk '{print $1}')
  echo "$((SECONDS - START)) s: load $LOAD"
  if awk "BEGIN{exit !($LOAD < $CORES)}"; then CALM=$((CALM + 1)); else CALM=0; fi
  [ "$CALM" -ge 3 ] && { echo "Calm after $((SECONDS - START)) seconds (load $LOAD on $CORES cores)"; exit 0; }
  sleep 10
done
echo "Still busy after $MOST seconds (load $LOAD on $CORES cores). The tests start anyway."
