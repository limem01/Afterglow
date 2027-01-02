import AppKit
import Network

/// Sends the song and the beat to iPads on the same Wi-Fi, while the user has switched that on. Main thread only.
final class Beamer {
    private var listener: NWListener?, guests: [ObjectIdentifier: (link: NWConnection, art: Bool, waiting: Int)] = [:]
    private var cover: CGImage?, jpeg: Data?, next = 0.0
    var connected: Bool { !guests.isEmpty }

    func run(_ on: Bool) {
        if !on { if listener != nil { listener?.cancel(); listener = nil; guests.values.forEach { $0.link.cancel() }; guests = [:] }; return }
        guard listener == nil, let l = try? NWListener(using: Beam.link) else { return }
        l.service = .init(name: "Afterglow", type: Beam.service)
        l.newConnectionHandler = { [weak self] c in
            guard let self, self.guests.count < 4 else { c.cancel(); return }
            let id = ObjectIdentifier(c)
            c.stateUpdateHandler = { [weak self] s in
                switch s { case .ready: self?.guests[id] = (c, false, 0); case .failed, .cancelled: self?.guests[id] = nil; default: break }
            }
            c.start(queue: .main)
            c.receive(minimumIncompleteLength: 1, maximumLength: 64) { [weak self] _, _, _, _ in self?.guests[id] = nil; c.cancel() }   // guests never speak, so this means goodbye
        }
        l.stateUpdateHandler = { [weak self, weak l] s in if case .failed = s { l?.cancel(); self?.listener = nil } }
        l.start(queue: .main); listener = l
    }
    func send(_ now: Double, art: CGImage?, _ make: () -> Beam) {
        guard connected, now > next else { return }
        next = now + 1 / 15
        if art !== cover {
            cover = art; jpeg = nil
            for k in guests.keys { guests[k]?.art = false }
            if let art { DispatchQueue.global(qos: .utility).async { [weak self] in
                let d = NSBitmapImageRep(cgImage: art).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
                DispatchQueue.main.async { if let self, self.cover === art { self.jpeg = d } }
            } }
        }
        let plain = make(), light = plain.packet
        for (k, g) in guests where g.waiting < 8 {          // a slow iPad skips messages instead of falling behind
            var data = light
            if !g.art, let jpeg { var b = plain; b.art = jpeg; data = b.packet; guests[k]?.art = true }
            guests[k]?.waiting += 1
            g.link.send(content: data, completion: .contentProcessed { [weak self] _ in self?.guests[k]?.waiting -= 1 })
        }
    }
}
