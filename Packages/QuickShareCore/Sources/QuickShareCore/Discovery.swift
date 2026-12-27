import Foundation
import Network

/// Used from the main queue; its callbacks arrive there too.
public final class Discovery: @unchecked Sendable {
    public static let type = "_FC9F5ED42C8A._tcp"
    static func randomID() -> String { String((0..<4).map { _ in "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ".randomElement()! }) }
    static func serviceName() -> String { (Data([0x23]) + Data(randomID().utf8) + Data([0xFC, 0x9F, 0x5E, 0, 0])).urlBase64 }

    private let browser = NWBrowser(for: .bonjourWithTXTRecord(type: type, domain: nil), using: .tcp)
    public init() {}

    /// Reports the full list on every change, including changed records: a phone that was already
    /// advertising only updates its record when it scans the code.
    public func start(_ update: @escaping @Sendable ([(endpoint: NWEndpoint, service: String, info: EndpointInfo)]) -> Void, working: @escaping @Sendable () -> Void = {}, problem: @escaping @Sendable (Failure) -> Void) {
        browser.stateUpdateHandler = { s in
            switch s {
            case .ready: working()
            // kDNSServiceErr_PolicyDenied: Local Network is off for this app.
            case .waiting(let e), .failed(let e): problem(e == .dns(-65570) ? .networkBlocked : .broken("search: \(e)"))
            default: break
            }
        }
        browser.browseResultsChangedHandler = { results, _ in
            update(results.compactMap { r in
                guard case let .service(name, _, _, _) = r.endpoint, case let .bonjour(txt) = r.metadata,
                      let n = txt.dictionary["n"], let d = Data(urlBase64: n), let i = EndpointInfo(d) else { return nil }
                return (r.endpoint, name, i)
            })
        }
        browser.start(queue: .main)
    }
    public func stop() { browser.cancel() }
}
