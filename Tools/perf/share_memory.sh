#!/bin/zsh
# Memory through one send and three 40 MB receives, against a pretend phone. Replaces the running Zenith while it runs.
cd "$(dirname "$0")/../.."; f(){ footprint $1 2>/dev/null | grep -oE 'Footprint: [0-9.]+ [KM]B' | head -1 | cut -c12-; }
APP=${APP:-$PWD/build/dd/Build/Products/Debug/Zenith.app}; K=$PWD/Packages/QuickShareCore/.build/debug/fakephone; T=$(mktemp -d /tmp/zmemt.XXXX); mkdir $T/in; head -c 40000000 /dev/urandom > $T/a.mov; cp docs/images/icon.png $T/p.png
pkill -x Zenith; sleep 1; ( sleep 7; exec perl -e 'alarm 40; exec @ARGV' $K visible "Mem Phone" $T/out >/dev/null 2>&1 ) &
open -n $APP --args -phoneSharing YES -phoneSharingToTray NO -phoneSharingFolder $T/in -ZenithShareTest YES -ZenithShareName "Mem Mac" -ZenithSharePick "Mem Phone" -ZenithShareSend $T/p.png; sleep 1; P=$(pgrep -x Zenith); sleep 4; o="searching $(f $P)"; wait; sleep 9; o="$o | picture sent $(f $P)"
for i in 1 2 3; do perl -e 'alarm 30; exec @ARGV' $K send "Mem Mac" $T/a.mov >/dev/null 2>&1; r=$?; sleep 14; o="$o | 40 MB received ($r) $(f $P)"; done; echo $o
cmp $T/a.mov $T/in/a.mov && echo "file same"
