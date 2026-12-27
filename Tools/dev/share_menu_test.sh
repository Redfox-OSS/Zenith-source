#!/bin/zsh
# Sends two files through the real Share menu entry to a pretend phone. Replaces the running Zenith while it runs.
cd "$(dirname "$0")/../.."; APP=$PWD/build/dd/Build/Products/Debug/Zenith.app; P=$PWD/Packages/QuickShareCore/.build/debug/fakephone; T=$(mktemp -d /tmp/zmenu.XXXX); head -c 5000000 /dev/urandom > $T/a.mov; echo hi > "$T/naïve.txt"; rm -f /tmp/zenith-share-qr.txt
pkill -x Zenith; sleep 1; open -n $APP --args -phoneSharing YES -phoneSharingVisible NO -ZenithShareTest YES; sleep 4
pluginkit -a $APP/Contents/PlugIns/ZenithShare.appex; pluginkit -e use -i dev.debz.zenith.share; sleep 2; pluginkit -m -v -p com.apple.share-services 2>/dev/null | grep -i zenith
cat > $T/s.swift <<'S'
import AppKit
let u = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) as NSURL }
let all = NSSharingService.sharingServices(forItems: Array(u)); print("in the Share menu:", all.map(\.title).joined(separator: ", "))
guard let z = all.first(where: { $0.title == "Zenith" }) else { print("Zenith is missing"); exit(1) }
NSApplication.shared.setActivationPolicy(.accessory); z.perform(withItems: Array(u)); RunLoop.main.run(until: Date().addingTimeInterval(6))
S
swift $T/s.swift $T/a.mov "$T/naïve.txt"
for i in {1..20}; do [[ -s /tmp/zenith-share-qr.txt ]] && break; sleep .5; done; [[ -s /tmp/zenith-share-qr.txt ]] || { echo "no code came up"; exit 1; }
perl -e 'alarm 40; exec @ARGV' $P scan "$(cat /tmp/zenith-share-qr.txt)" $T/out > $T/p.log 2>&1; echo "phone: exit $?"; cmp $T/a.mov $T/out/a.mov && cmp "$T/naïve.txt" "$T/out/naïve.txt" && echo "files same"
