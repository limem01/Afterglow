import Foundation
import Network

/// What the Mac tells an iPad on the same Wi-Fi, about fifteen times a second. It only goes one way: nothing can be controlled through it.
struct Beam: Codable {
    static let service = "_afterglow._tcp"
    var title = "", artist = "", duration = 0.0, position = 0.0, playing = false
    var period = 0.5, anchorAgo = 0.0, confidence = 0.0          // the beat, relative to the moment of sending
    var bass: Float = 0, loud: Float = 0, high: Float = 0
    var art: Data?                                               // only when the cover changes

    /// Four bytes of length, then the message.
    var packet: Data? {
        guard let body = try? JSONEncoder().encode(self) else { return nil }
        return withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body
    }
    static func read(_ c: NWConnection, _ got: @escaping (Beam) -> Void, _ ended: @escaping () -> Void) {
        c.receive(minimumIncompleteLength: 4, maximumLength: 4) { d, _, _, e in
            guard e == nil, let d, d.count == 4 else { ended(); return }
            let n = d.reduce(0) { $0 << 8 | Int($1) }
            guard n > 0, n < 4_000_000 else { c.cancel(); ended(); return }
            c.receive(minimumIncompleteLength: n, maximumLength: n) { d, _, _, e in
                guard e == nil, let d, d.count == n else { ended(); return }
                if let b = try? JSONDecoder().decode(Beam.self, from: d) { got(b) }
                read(c, got, ended)
            }
        }
    }
    static var link: NWParameters { let t = NWProtocolTCP.Options(); t.noDelay = true; t.enableKeepalive = true; t.keepaliveIdle = 5; return NWParameters(tls: nil, tcp: t) }
}
