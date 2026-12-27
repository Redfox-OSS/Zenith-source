#!/bin/zsh
# The real app against a pretend phone, over the real network, both ways. Replaces the running Zenith while it runs.
# Needs Local Network allowed for Zenith; waits for the answer.   Tools/dev/share_e2e.sh
cd "$(dirname "$0")/../.."; APP=$PWD/build/dd/Build/Products/Debug/Zenith.app; P=$PWD/Packages/QuickShareCore/.build/debug/fakephone; T=$(mktemp -d /tmp/zse2e.XXXX); mkdir $T/in $T/src $T/src/folder
head -c 40000000 /dev/urandom > $T/src/big.mov; echo hello > "$T/src/naïve.txt"; echo inside > $T/src/folder/a.txt; echo mine > "$T/in/naïve.txt"; rm -f /tmp/zenith-share-qr.txt; since=$(date "+%Y-%m-%d %H:%M:%S")
pkill -x Zenith; sleep 1
open -n $APP --args -phoneSharing YES -phoneSharingToTray NO -phoneSharingFolder $T/in -ZenithShareTest YES -ZenithShareName "Zenith Test" -ZenithShareSend "$T/src/big.mov|$T/src/naïve.txt|$T/src/folder"
for i in {1..60}; do [[ -s /tmp/zenith-share-qr.txt ]] && break; sleep .3; done
# While the code waits, a file comes in: it must step aside and come back.
for n in {1..5}; do $P send "Zenith Test" $T/src/big.mov "$T/src/naïve.txt" > $T/p1.log 2>&1; r=$?; [[ $r == 0 ]] && break; done; echo "phone to Mac, while a code waits: exit $r"
cmp $T/src/big.mov $T/in/big.mov && cmp "$T/src/naïve.txt" "$T/in/naïve 2.txt" && [[ $(cat "$T/in/naïve.txt") == mine ]] && echo "  files same, existing file kept"
sleep 11
perl -e 'alarm 60; exec @ARGV' $P scan "$(cat /tmp/zenith-share-qr.txt)" $T/out > $T/p2.log 2>&1; echo "Mac to phone, same code: exit $?"
cmp $T/src/big.mov $T/out/big.mov && cmp "$T/src/naïve.txt" "$T/out/naïve.txt" && unzip -p $T/out/folder.zip | grep -q inside && echo "  files same, folder arrived as zip"
P1=$(pgrep -x Zenith); sleep 6; echo "memory $(footprint $P1 2>/dev/null | grep -oE 'Footprint: [0-9.]+ [KM]B' | head -1)"; tail -2 $T/p1.log $T/p2.log
/usr/bin/log show --start "$since" --style compact --info --predicate 'subsystem == "dev.debz.zenith" AND category == "share"' 2>/dev/null | sed 1d | cut -c12-23,52-170 | tail -25
