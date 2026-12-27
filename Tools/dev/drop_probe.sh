#!/bin/zsh
# Which Zenith window would take a drop over the open tray? With and without "keep the island still". Leaves the running Zenith alone.
# "another app" everywhere means the running Zenith's panel was open on top; move the pointer away and run it again.
cd "$(dirname "$0")/../.."; W=$(mktemp -d /tmp/zdrop.XXXX); n=zpdrop; A=$W/$n.app; ditto build/dd/Build/Products/Debug/Zenith.app $A; I=$A/Contents/Info.plist
plutil -replace CFBundleIdentifier -string dev.debz.zperf.$n $I; mv $A/Contents/MacOS/Zenith $A/Contents/MacOS/$n; plutil -replace CFBundleExecutable -string $n $I; codesign --force --deep -s - $A 2>/dev/null
for pin in YES NO; do perl -e 'alarm 15; exec @ARGV' $A/Contents/MacOS/$n -ZenithNoProviders YES -welcomeShown YES -showMenuBarIcon NO -phoneSharing YES -pinnedSpace $pin -ZenithDropProbe $W/$pin.txt >/dev/null 2>&1; echo "== keep still: $pin"; cat $W/$pin.txt; done
# Leave nothing behind: a copy that stays open draws a second island and takes over the Activity API socket.
pkill -f "$W/"; for a in $W/*.app; do /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u $a 2>/dev/null; done; [[ $W == /tmp/z*.* ]] && rm -rf "$W"
