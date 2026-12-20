#!/bin/bash
# Dump the Mac app's per-second advertisement log as TSV, to line up against
# the iPhone probe's motion log.
#
#   scripts/dump_mac_adverts.sh 10m > /tmp/mac.tsv
#
# The Mac reads the AirPods' Bluetooth broadcasts whatever they are connected
# to, so it can watch them while the iPhone has them, giving ground truth for
# buds_in_ear and buds_in_case at one-second resolution.
set -euo pipefail
WINDOW="${1:-10m}"
printf 'time\tear\tcase\traw\treported\trssi\tstatus\tchg\tadverts\n'
/usr/bin/log show --last "$WINDOW" \
    --predicate 'subsystem == "com.jashmehta.ineartime" AND category == "adverts"' \
    --info --debug 2>/dev/null \
| awk '
  /no adverts heard/ {
      split($2, t, "+"); printf "%s\t-\t-\tsilent\t-\t-\t-\t-\t0\n", t[1]; next
  }
  /ear=/ {
      split($2, t, "+")
      ear=cse=raw=rep=rssi=st=chg=adv="-"
      for (i = 1; i <= NF; i++) {
          if ($i ~ /^ear=/)      { sub(/^ear=/, "", $i);      ear = $i }
          if ($i ~ /^case=/)     { sub(/^case=/, "", $i);     cse = $i }
          if ($i ~ /^raw=/)      { sub(/^raw=/, "", $i);      raw = $i }
          if ($i ~ /^reported=/) { sub(/^reported=/, "", $i); rep = $i }
          if ($i ~ /^rssi=/)     { sub(/^rssi=/, "", $i);     rssi = $i }
          if ($i ~ /^status=/)   { sub(/^status=/, "", $i);   st = $i }
          if ($i ~ /^chg=/)      { sub(/^chg=/, "", $i);      chg = $i }
          if ($i ~ /^adverts=/)  { sub(/^adverts=/, "", $i);  adv = $i }
      }
      printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", t[1], ear, cse, raw, rep, rssi, st, chg, adv
  }'
