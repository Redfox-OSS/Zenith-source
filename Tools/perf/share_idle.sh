#!/bin/zsh
# Phone sharing at rest: a minute with this Mac visible to phones must cost what a minute without it costs.
cd "$(dirname "$0")/../.."; APP=build/dd/Build/Products/Release/Zenith.app
cpu(){ ps -o cputime= -p $1 | awk -F'[:.]' '{print $1*60+$2+$3/100}'; }
pkill -x Zenith; sleep 1; open -n $APP --args -phoneSharing YES; sleep 14; P=$(pgrep -x Zenith); a=$(cpu $P)
w=$(top -l 2 -s 60 -pid $P -stats pid,idlew | tail -1 | awk '{print $2}'); b=$(cpu $P)
echo "sharing on, 60 s: $(echo "$b-$a"|bc) s CPU, $w idle wakeups, $(footprint $P 2>/dev/null | grep -oE 'Footprint: [0-9.]+ [KM]B' | head -1), last input $(( $(ioreg -c IOHIDSystem -r -d1 | awk '/"HIDIdleTime"/{print $NF; exit}') / 1000000000 )) s ago"
lsof -nP -p $P -iTCP -sTCP:LISTEN -a 2>/dev/null | tail -n +2 | awk '{print "listening:",$9}'
