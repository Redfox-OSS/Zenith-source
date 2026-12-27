#!/bin/zsh
# Pictures of every phone sharing state, from a renamed copy so the running Zenith is left alone.
# Tools/dev/share_shots.sh <folder> <picture file> [states…]
cd "$(dirname "$0")/../.."; O=$1; F=$2; shift 2; mkdir -p $O; W=$(mktemp -d /tmp/zshare.XXXX); st=($@); [[ $#st == 0 ]] && st=(looking none choose scan waiting sending sent offer receiving received failed drag)
for s in $st; do ( n=zs$s; A=$W/$n.app; ditto build/dd/Build/Products/Debug/Zenith.app $A; I=$A/Contents/Info.plist
  plutil -replace CFBundleIdentifier -string dev.debz.zperf.$n $I; mv $A/Contents/MacOS/Zenith $A/Contents/MacOS/$n; plutil -replace CFBundleExecutable -string $n $I; codesign --force --deep -s - $A 2>/dev/null
  x=(-ZenithPreviewShare $s); [[ $s == drag ]] && x=(-ZenithPreviewTray targeted -phoneSharing YES)
  perl -e 'alarm 20; exec @ARGV' $A/Contents/MacOS/$n -ZenithNoProviders YES -welcomeShown YES -showMenuBarIcon NO -ZenithPreviewShareFile $F -ZenithPicture $O/$s.png $x >/dev/null 2>&1; defaults delete dev.debz.zperf.$n 2>/dev/null ) & (( ++k % 3 == 0 )) && wait; done; wait
# Leave nothing behind: a copy that stays open draws a second island and takes over the Activity API socket.
pkill -f "$W/"; for a in $W/*.app; do /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u $a 2>/dev/null; done; [[ $W == /tmp/z*.* ]] && rm -rf "$W"
