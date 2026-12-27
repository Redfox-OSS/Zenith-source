// fakephone scan <qr link> <folder> [accept|reject|full|vanish]   receive from the app, as a phone that scanned the code
// fakephone visible <its name> <folder> [accept|reject|…]            receive from the app, picked by name
// fakephone send <name on the network> <files...>                  send to the app, as a phone called "Pretend S23"
// fakephone link <name on the network> <link>
import Foundation
import QuickShareCore

setbuf(stdout, nil)
let a = Array(CommandLine.arguments.dropFirst())
func done(_ e: Failure?) { print(e.map { "phone: \($0)" } ?? "phone: finished"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { exit(e == nil ? 0 : 1) } }
let find = Discovery(); var sender: Sender?
switch a.first {
case "scan":
    let dir = URL(fileURLWithPath: a[2]); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try SimPhone.run(qrURL: a[1], hidden: true, dir: dir, answer: .init(rawValue: a.count > 3 ? a[3] : "accept")!, log: { print("phone:", $0) }, finished: done)
case "visible":
    let dir = URL(fileURLWithPath: a[2]); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try SimPhone.runVisible(name: a[1], dir: dir, answer: .init(rawValue: a.count > 3 ? a[3] : "accept")!, log: { print("phone:", $0) }, finished: done)
case "send", "link":
    find.start({ l in
        guard sender == nil, let d = l.first(where: { $0.info.name == a[1] }) else { return }
        let s = Sender(to: d.endpoint, files: a[0] == "send" ? a.dropFirst(2).map { URL(fileURLWithPath: $0) } : [], link: a[0] == "link" ? URL(string: a[2]) : nil, qr: nil, myName: "Pretend S23")
        s.paired = { print("phone: PIN", $0) }; s.accepted = { print("phone: accepted") }; s.finished = done; sender = s; s.start()
    }, problem: { print("phone:", $0) })
default: print("scan | send | link"); exit(2)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 120) { print("phone: timed out"); exit(3) }
dispatchMain()
