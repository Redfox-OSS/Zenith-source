#!/bin/zsh
# Sends a file through "Send with Zenith" (the Finder right-click service) to a pretend phone. Replaces the running Zenith while it runs.
cd "$(dirname "$0")/../.."; APP=$PWD/build/dd/Build/Products/Debug/Zenith.app; P=$PWD/Packages/QuickShareCore/.build/debug/fakephone; T=$(mktemp -d /tmp/zserv.XXXX); head -c 5000000 /dev/urandom > $T/a.mov;
pkill -x Zenith; sleep 1; /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f $APP; /System/Library/CoreServices/pbs -update; open -n $APP --args -phoneSharing YES -phoneSharingVisible NO -ZenithSharePick "Service Phone"; sleep 4
cat > $T/s.swift <<'S'
import AppKit
let pb = NSPasteboard(name: .init("service-test")); pb.clearContents(); pb.writeObjects([URL(fileURLWithPath: CommandLine.arguments[1]) as NSURL])
print("service answered:", NSPerformService("Send with Zenith", pb))
S
perl -e 'alarm 40; exec @ARGV' $P visible "Service Phone" $T/out > $T/p.log 2>&1 & w=$!
swift $T/s.swift $T/a.mov; wait $w; echo "phone: exit $?"; cmp $T/a.mov $T/out/a.mov && echo "file same"
