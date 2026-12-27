#!/bin/zsh
# CPU of the running Zenith, counting only 10 s stretches in which nobody touched the Mac. Restarts nothing.
# Stops after a minute's worth of quiet, or 40 minutes.   Tools/perf/quiet_cpu.sh
cpu(){ ps -o cputime= -p $1 | awk -F'[:.]' '{print $1*60+$2+$3/100}'; }
idle(){ echo $(( $(ioreg -c IOHIDSystem -r -d1 | awk '/"HIDIdleTime"/{print $NF; exit}') / 1000000000 )); }
P=$(pgrep -x Zenith); q=(); u=()
for i in {1..240}; do a=$(cpu $P) || exit 1; sleep 10; b=$(cpu $P); d=$(echo "$b-$a"|bc); if (( $(idle) >= 13 )); then q+=($d); else u+=($d); fi; (( $#q >= 6 )) && break; done
echo "quiet: $(echo ${(j:+:)q:-0}|bc) s in $(( $#q * 10 )) s ($q)"; echo "in use: $(echo ${(j:+:)u:-0}|bc) s in $(( $#u * 10 )) s (${u[1,12]})"
