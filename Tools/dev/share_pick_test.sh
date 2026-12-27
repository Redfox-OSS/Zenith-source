#!/bin/zsh
# Sends to a pretend phone picked by name, which turns up 7 s after the search began: accepted, then declined. Replaces the running Zenith while it runs.
cd "$(dirname "$0")/../.."; APP=$PWD/build/dd/Build/Products/Debug/Zenith.app; P=$PWD/Packages/QuickShareCore/.build/debug/fakephone; T=$(mktemp -d /tmp/zpick.XXXX); head -c 20000000 /dev/urandom > $T/a.mov
for answer in accept reject; do
  pkill -x Zenith; sleep 1; since=$(date "+%Y-%m-%d %H:%M:%S")
  ( sleep 7; exec perl -e 'alarm 25; exec @ARGV' $P visible "Pretend Pixel $answer" $T/$answer $answer > $T/$answer.log 2>&1 ) & w=$!
  open -n $APP --args -phoneSharing YES -phoneSharingVisible NO -ZenithShareTest YES -ZenithSharePick "Pretend Pixel $answer" -ZenithShareSend $T/a.mov
  wait $w; echo "$answer: phone exit $?"; [[ $answer == accept ]] && cmp $T/a.mov $T/accept/a.mov && echo "  file same"; sleep 1
  /usr/bin/log show --start "$since" --style compact --info --predicate 'subsystem == "dev.debz.zenith" AND category == "share"' 2>/dev/null | grep -oE '(send: phone sent: response|send: all.*|not sent.*)' | sed 's/^/  /'
done
