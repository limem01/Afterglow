import AppKit


/// The song playing in Spotify or Music, its artwork, colours and lyrics. Main thread only.
final class Player: ObservableObject {
    static let shared = Player()
    @Published var track = Track()
    @Published var playing = false
    @Published var artwork: CGImage?
    @Published var colors = Palette.fallback
    @Published var lyrics = Lyrics()
    @Published var lyricsNote = ""
    @Published var problem: String?
    @Published var demo = false

    private enum App: String, CaseIterable { case spotify = "com.spotify.client", music = "com.apple.Music" }
    private struct Reading { var app: App, state: String, track: Track, position: Double, art: String, at: Date }
    private var app: App?
    private var anchor = 0.0, anchorDate = Date()
    /// Until then the player may still report where it was before a seek.
    private var settled = Date.distantPast
    private var answered = Date.distantPast
    private var generation = 0
    private let queue = DispatchQueue(label: "afterglow.player")   // scripts run only here
    private var scripts: [String: NSAppleScript] = [:]             // touched only on `queue`
    private var timer: Timer?
    private var busy = false

    var position: Double { playing ? anchor + Date().timeIntervalSince(anchorDate) : anchor }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
        for n in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            DistributedNotificationCenter.default().addObserver(forName: .init(n), object: nil, queue: .main) { [weak self] _ in self?.poll() }
        }
        poll()
    }

    private func run(_ source: String) -> (NSAppleEventDescriptor?, Int) {
        let s = scripts[source] ?? NSAppleScript(source: source)!
        scripts[source] = s
        var error: NSDictionary?
        let r = s.executeAndReturnError(&error)
        return error == nil ? (r, 0) : (nil, error?[NSAppleScript.errorNumber] as? Int ?? -1)
    }

    private func poll() {
        guard !demo, !busy else { return }
        busy = true
        // Ask only apps that are already open: a script would otherwise launch them.
        let open = App.allCases.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.rawValue).isEmpty }
        queue.async { [self] in
            var readings: [Reading] = [], denied = false
            for a in open {
                let art = a == .spotify ? "artwork url of current track" : "persistent ID of current track"
                let before = Date()
                let (r, code) = run("tell application id \"\(a.rawValue)\" to get {player state as string, name of current track, artist of current track, duration of current track, player position, \(art)}")
                if code == -1743 { denied = true }
                guard let r, r.numberOfItems == 6 else { continue }
                let length = r.atIndex(4)!.doubleValue / (a == .spotify ? 1000 : 1)
                readings.append(Reading(app: a, state: r.atIndex(1)?.stringValue ?? "",
                    track: Track(title: r.atIndex(2)?.stringValue ?? "", artist: r.atIndex(3)?.stringValue ?? "", duration: length),
                    position: r.atIndex(5)!.doubleValue, art: r.atIndex(6)?.stringValue ?? "",
                    at: before.addingTimeInterval(Date().timeIntervalSince(before) / 2)))
            }
            let best = readings.first { $0.state == "playing" } ?? readings.first
            DispatchQueue.main.async { [self] in
                busy = false
                guard !demo else { return }
                let note = denied ? "Allow Afterglow to control your music app in System Settings > Privacy & Security > Automation." : nil
                if problem != note { problem = note }
                // One unanswered question does not mean the music stopped: the player may just be busy.
                if best != nil { answered = Date() } else if playing, !open.isEmpty, !denied, Date().timeIntervalSince(answered) < 20 { return }
                apply(best)
            }
        }
    }

    private func apply(_ r: Reading?) {
        guard let r else { if playing { anchor = position; playing = false }; app = nil; return }
        app = r.app
        let now = r.state == "playing", expected = position
        let real = r.position + (now ? Date().timeIntervalSince(r.at) : 0)
        // Small differences are mostly measurement noise, so lean towards them instead of jumping.
        let jump = now != playing || r.track != track || abs(real - expected) > 0.75
        if Date() > settled || r.track != track {
            anchor = jump || !now ? real : expected + (real - expected) * 0.25
            anchorDate = Date()
        } else if now != playing { anchor = expected; anchorDate = Date() }
        if now != playing { playing = now }
        if r.track != track { track = r.track; load(r) }
    }

    private func load(_ r: Reading) {
        generation += 1
        let g = generation, t = r.track
        lyrics = Lyrics(); lyricsNote = "Looking for lyrics…"
        Task { @MainActor in
            var data: Data?
            if r.app == .spotify, let u = URL(string: r.art), u.scheme == "https" { data = try? await URLSession.shared.data(from: u).0 }
            else if r.app == .music {
                data = await withCheckedContinuation { c in
                    queue.async { [self] in c.resume(returning: run("tell application id \"com.apple.Music\" to get data of artwork 1 of current track").0?.data) }
                }
            }
            guard g == generation else { return }
            setArtwork(data.flatMap { NSImage(data: $0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) })
        }
        Task { @MainActor in
            do {
                let l = try await LyricsSource.fetch(title: t.title, artist: t.artist, duration: t.duration)
                guard g == generation else { return }
                lyrics = l ?? Lyrics()
                lyricsNote = l == nil ? "No synced lyrics for this song" : l!.exact ? "Lyrics timed word by word" : "Lyrics timed by line, words estimated"
            } catch { if g == generation { lyricsNote = "Could not reach the lyrics service" } }
        }
    }

    func setArtwork(_ image: CGImage?) {
        artwork = image
        if let image, let c = Palette.pick(image) { colors = c }
    }

    // MARK: Controls
    private func tell(_ command: String) {
        guard let app else { return }
        queue.async { [self] in
            _ = run("tell application id \"\(app.rawValue)\" to \(command)")
            DispatchQueue.main.async { self.poll() }
        }
    }
    func toggle() { if demo { anchor = position; anchorDate = Date(); playing.toggle() } else { tell("playpause") } }
    func next() { if !demo { tell("next track") } }
    func previous() { if !demo { tell("previous track") } }
    func skip(_ s: Double) { seek(to: position + s) }
    func seek(to s: Double) {
        let to = min(max(0, s), max(0, track.duration - 1))
        anchor = to; anchorDate = Date(); settled = Date().addingTimeInterval(0.8)
        if !demo { tell(String(format: "set player position to %.1f", to)) }
    }

    // MARK: Demo
    func setDemo(_ on: Bool) {
        guard on != demo else { return }
        generation += 1; demo = on; playing = false; anchor = 0; track = Track(); lyrics = Lyrics(); artwork = nil; lyricsNote = ""
        guard on else { poll(); return }
        app = nil; problem = nil
        track = Track(title: "Midnight Demo", artist: "Afterglow", duration: 32)
        setArtwork(Palette.demoArt())
        let text = ["City lights are calling out my name", "Every star is falling through the rain", "We keep running, running through the night", "Till the morning paints the sky with fire"]
        let lrc = (0..<8).map { String(format: "[00:%05.2f] %@", Double($0) * 4 + 0.5, text[$0 % 4]) }.joined(separator: "\n")
        lyrics = Lyrics(phrases: LyricsSource.stage(LyricsSource.parseLRC(lrc, 32)))
        lyricsNote = "Built-in demo, no sound"
        anchorDate = Date(); playing = true
    }
    func loopDemo() { if demo, position >= track.duration { anchor = 0; anchorDate = Date() } }
}
