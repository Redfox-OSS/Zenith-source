import Foundation
import IslandCore

/// One message on Zenith's socket: a JSON object per line (PLAN §12, ADR 0013).
///
///     {"op":"upsert","id":"build","title":"Building","subtitle":"Zenith","symbol":"hammer",
///      "trailing":"42%","progress":0.42,"tint":"#FF9F0A","priority":"ambient","ttl":600}
///     {"op":"peek","id":"deploy","title":"Deployed","trailing":"Done","seconds":2}
///     {"op":"end","id":"build"}
///     {"op":"claude","event":{…the hook's own JSON from Claude Code…}}
///     {"op":"build","event":"start","tool":"gradle","dir":"/path","project":"app","tasks":"assembleDebug"}
///     {"op":"upsert","id":"focus","title":"Focus","trailing":"24:10","action":"Pause"}
///     {"op":"subscribe"}
///
/// Ids are namespaced ("api.build") so a script can't replace a built-in activity. `action` puts a button on the
/// open card; pressing it, or removing the activity with the card's ×, sends an `ActivityEvent` to every client that
/// subscribed (ADR 0016).
public enum ActivityMessage: Equatable, Sendable {
    case upsert(Activity, ttl: TimeInterval?)
    case peek(Activity, seconds: Double)
    case end(id: String)
    case claude(ClaudeHookEvent)
    case build(GradleBuildEvent)
    /// Keep this connection open and write `ActivityEvent` lines to it.
    case subscribe

    public static let idPrefix = "api."
    public static let maxTTL: TimeInterval = 24 * 3600
    /// An action button's title fits the open card beside the trailing value.
    public static let maxActionLength = 16

    public enum ParseError: Error, Equatable { case notJSON, unknownOp, missing(String) }

    public static func parse(_ data: Data) throws(ParseError) -> ActivityMessage {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw .notJSON }
        switch o["op"] as? String {
        case "upsert", "show":
            var a = try activity(o, defaultPriority: .ambient)
            a.actionTitle = string(o["action"], max: maxActionLength)
            a.dismissible = true
            let ttl = (o["ttl"] as? NSNumber).map { min(maxTTL, max(1, $0.doubleValue)) }
            return .upsert(a, ttl: ttl)
        case "peek":
            let a = try activity(o, defaultPriority: .hud)
            let s = (o["seconds"] as? NSNumber)?.doubleValue ?? 2
            return .peek(a, seconds: min(10, max(0.8, s)))
        case "end":
            guard let id = string(o["id"]) else { throw .missing("id") }
            return .end(id: idPrefix + id)
        case "claude":
            guard let e = o["event"] as? [String: Any] else { throw .missing("event") }
            return .claude(ClaudeHookEvent(e, hostApp: o["app"] as? String))
        case "build":
            guard let e = GradleBuildEvent(o) else { throw .missing("event, dir") }
            return .build(e)
        case "subscribe":
            return .subscribe
        default:
            throw .unknownOp
        }
    }

    private static func string(_ v: Any?, max: Int = 80) -> String? {
        guard let s = v as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(max))
    }

    private static func activity(_ o: [String: Any], defaultPriority: ActivityPriority) throws(ParseError) -> Activity {
        guard let id = string(o["id"], max: 64) else { throw .missing("id") }
        guard let title = string(o["title"]) else { throw .missing("title") }
        let priority: ActivityPriority = switch o["priority"] as? String {
        case "timer": .timerEnding
        case "critical": .critical
        case "hud", "alert": .hud
        case "ambient": .ambient
        default: defaultPriority
        }
        let progress = (o["progress"] as? NSNumber).map { min(1, max(0, $0.doubleValue)) }
        return Activity(id: idPrefix + id, priority: priority, title: title, subtitle: string(o["subtitle"]),
                        symbol: string(o["symbol"], max: 60) ?? "app.badge", trailingText: string(o["trailing"], max: 12),
                        progress: progress, tint: string(o["tint"]).flatMap(ActivityTint.init(hex:))?.readableOnBlack)
    }
}

/// The parts of a Claude Code hook event Zenith uses (https://docs.claude.com/en/docs/claude-code/hooks).
public struct ClaudeHookEvent: Equatable, Sendable {
    public var name: String
    public var sessionID: String
    public var cwd: String?
    public var message: String?
    public var toolName: String?
    /// The file a tool works on (Edit, Write, Read), if any.
    public var toolFile: String?
    /// Bundle id of the app the session runs in (the Claude app, Terminal, an editor), when the
    /// hook could tell. Added by Zenith's hook script, not by Claude Code.
    public var hostApp: String?

    public init(name: String, sessionID: String, cwd: String? = nil, message: String? = nil, toolName: String? = nil, toolFile: String? = nil,
                hostApp: String? = nil) {
        self.hostApp = Self.bundleID(hostApp)
        self.name = name
        self.sessionID = sessionID
        self.cwd = cwd
        self.message = message
        self.toolName = toolName
        self.toolFile = toolFile
    }

    init(_ o: [String: Any], hostApp: String? = nil) {
        self.hostApp = Self.bundleID(hostApp)
        name = o["hook_event_name"] as? String ?? ""
        sessionID = o["session_id"] as? String ?? "default"
        cwd = o["cwd"] as? String
        message = o["message"] as? String
        toolName = o["tool_name"] as? String
        let input = o["tool_input"] as? [String: Any]
        toolFile = (input?["file_path"] as? String ?? input?["notebook_path"] as? String)
    }

    /// A plausible bundle id ("com.apple.Terminal"), or nil.
    static func bundleID(_ s: String?) -> String? {
        guard let s, !s.isEmpty, s.count <= 155, s.contains("."),
              s.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-") }) else { return nil }
        return s
    }
}

/// A Gradle build starting or ending, from Zenith's Gradle init script (Tools/gradle).
public struct GradleBuildEvent: Equatable, Sendable {
    public var ended: Bool
    public var failed: Bool
    /// The build's root directory: one build per directory at a time (Gradle locks it).
    public var dir: String
    public var project: String
    /// The tasks asked for, shortened ("assembleDebug").
    public var tasks: String?
    /// Started from Android Studio (clicking it brings Studio forward).
    public var fromIDE: Bool
    /// Android Studio's project sync rather than a build.
    public var sync: Bool

    public init(ended: Bool, failed: Bool = false, dir: String, project: String, tasks: String? = nil, fromIDE: Bool = false, sync: Bool = false) {
        self.ended = ended
        self.failed = failed
        self.dir = dir
        self.project = project
        self.tasks = tasks
        self.fromIDE = fromIDE
        self.sync = sync
    }

    init?(_ o: [String: Any]) {
        let event = o["event"] as? String
        guard event == "start" || event == "end", let dir = o["dir"] as? String, !dir.isEmpty else { return nil }
        func text(_ k: String, _ max: Int) -> String? {
            guard let s = (o[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
            return String(s.prefix(max))
        }
        self.init(ended: event == "end", failed: o["failed"] as? Bool ?? false, dir: String(dir.prefix(1024)),
                  project: text("project", 60) ?? URL(fileURLWithPath: dir).lastPathComponent,
                  tasks: text("tasks", 60), fromIDE: o["ide"] as? Bool ?? false, sync: o["sync"] as? Bool ?? false)
    }
}
