import MediaPlayer
import Network
import SwiftUI

enum PadSource: Int, CaseIterable, Identifiable {
    case music, listen, mac
    var id: Int { rawValue }
    var name: String { ["Apple Music on this iPad", "Listen to the room", "My Mac"][rawValue] }
    var icon: String { ["music.note", "waveform", "macbook"][rawValue] }
    var about: String { [
        "Play a song in the Music app.",
        "Works with Spotify or any speaker nearby. Uses the microphone, so not with headphones.",
        "Shows what your Mac plays. In Afterglow on the Mac, switch on Settings > General > Show it on my iPad too."][rawValue] }
}

/// The song on screen, wherever it comes from. Main thread only.
final class Player: ObservableObject {
    static let shared = Player()
    @Published var track = Track()
    @Published var playing = false
    @Published var artwork: CGImage?
    @Published var colors = Palette.fallback
    @Published var lyrics = Lyrics()
    @Published var lyricsNote = ""
    @Published var note = ""
    @Published var demo = false
    let ear = PadEar()
    private(set) var beam: (message: Beam, at: Double)?
    private var source = PadSource.music, started = false, anchor = 0.0, anchorDate = Date(), settled = Date.distantPast, generation = 0
    private var timer: Timer?, music: MPMusicPlayerController?
    private var browser: NWBrowser?, link: NWConnection?, macName = ""

    var position: Double { playing ? anchor + Date().timeIntervalSince(anchorDate) : anchor }
    /// Only the Music app lets another app control it.
    var controllable: Bool { demo || (source == .music && music != nil) }

    func use(_ s: PadSource) {
        guard !demo else { source = s; return }
        if started, s == source { return }
        stop(); source = s; started = true; clear()
        switch s {
        case .music: startMusic()
        case .listen:
            ear.onSong = { [weak self] title, artist, art, at in self?.recognised(title, artist, art, at) }
            ear.start(recognise: true)
        case .mac: startBrowsing()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }
    private func stop() {
        timer?.invalidate(); timer = nil; ear.stop(); ear.onSong = nil; music = nil
        browser?.cancel(); browser = nil; link?.cancel(); link = nil; beam = nil; started = false
    }
    private func clear() { generation += 1; playing = false; anchor = 0; track = Track(); lyrics = Lyrics(); artwork = nil; lyricsNote = ""; note = "" }
    /// In the background there is nothing to show, so let go of the microphone and the network.
    func pauseAll() { if started { stop() } }
    func resume() { if !demo { use(chosen) } }
    private var chosen: PadSource { PadSource(rawValue: Settings.shared.source) ?? .music }

    private func poll() {
        guard !demo else { return }
        switch source {
        case .music: pollMusic()
        case .listen:
            if !ear.running { ear.start(recognise: true) }
            let on = ear.running && ear.quiet < 3
            if on != playing { anchor = position; anchorDate = Date(); playing = on }
            say(ear.problem ?? (!on ? "Play some music near the iPad" : track.title.isEmpty ? "Listening for the song…" : ""))
        case .mac:
            if let b = beam, CACurrentMediaTime() - b.at > 3 { link?.cancel(); link = nil; beam = nil; anchor = position; playing = false }
            if link == nil { say("Looking for your Mac. Both need the same Wi-Fi.") }
        }
    }
    private func say(_ s: String) { if note != s { note = s } }
    private func place(_ real: Double, _ now: Bool) {
        let expected = position, jump = now != playing || abs(real - expected) > 0.75
        guard Date() > settled || now != playing else { return }
        anchor = jump ? real : expected + (real - expected) * 0.2; anchorDate = Date()
        if now != playing { playing = now }
    }
    private func begin(_ t: Track) { track = t; generation += 1; ear.newSong(); findLyrics(t) }

    // MARK: Apple Music
    private func startMusic() {
        MPMediaLibrary.requestAuthorization { s in DispatchQueue.main.async { [self] in
            guard source == .music, started else { return }
            if s == .authorized { music = .systemMusicPlayer } else { say("Allow Media & Apple Music in Settings > Apps > Afterglow.") }
        } }
    }
    private func pollMusic() {
        guard let m = music else { return }
        guard let i = m.nowPlayingItem else { if playing { playing = false }; say("Play a song in the Music app"); return }
        say(""); let now = m.playbackState == .playing
        if now, Settings.shared.beatSync { ear.start(recognise: false) } else if !now { ear.stop() }
        let t = Track(title: i.title ?? "", artist: i.artist ?? "", duration: i.playbackDuration)
        if t != track { begin(t); settled = .distantPast; setArtwork(i.artwork?.image(at: CGSize(width: 800, height: 800))?.cgImage); anchor = m.currentPlaybackTime; anchorDate = Date(); playing = now }
        let at = m.currentPlaybackTime; if at.isFinite { place(at, now) }
    }

    // MARK: Listening
    private func recognised(_ title: String, _ artist: String, _ art: URL?, _ at: Double) {
        guard source == .listen, !demo else { return }
        let t = Track(title: title, artist: artist, duration: 0)
        if t != track {
            begin(t); let g = generation
            Task { @MainActor in
                let d = await art.asyncData(); if g == generation { setArtwork(d.flatMap { UIImage(data: $0)?.cgImage }) }
            }
        }
        anchor = at; anchorDate = Date(); playing = true; say("")
    }

    // MARK: The Mac
    private func startBrowsing() {
        let b = NWBrowser(for: .bonjour(type: Beam.service, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] found, _ in if let e = found.first?.endpoint { self?.connect(e) } }
        b.start(queue: .main); browser = b
    }
    private func connect(_ e: NWEndpoint) {
        guard link == nil else { return }
        let c = NWConnection(to: e, using: Beam.link); link = c
        c.stateUpdateHandler = { [weak self, weak c] s in
            switch s {
            case .failed, .cancelled:
                guard let self, self.link === c || self.link == nil, self.source == .mac, self.started else { return }
                self.link = nil; self.browser?.cancel()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if self.source == .mac, self.started, self.link == nil { self.startBrowsing() } }
            default: break
            }
        }
        c.start(queue: .main)
        Beam.read(c, { [weak self, weak c] b in if let self, self.link === c { self.received(b) } }, { [weak c] in c?.cancel() })
    }
    private func received(_ b: Beam) {
        guard source == .mac, !demo else { return }
        beam = (b, CACurrentMediaTime())
        let t = Track(title: b.title, artist: b.artist, duration: b.duration)
        if t != track { begin(t); anchor = b.position; anchorDate = Date(); playing = b.playing }
        if let d = b.art { setArtwork(UIImage(data: d)?.cgImage) }
        place(b.position, b.playing)
        say(b.title.isEmpty ? "Connected. Play a song on your Mac" : "")
    }

    // MARK: Shared
    private func findLyrics(_ t: Track) {
        lyrics = Lyrics(); guard !t.title.isEmpty else { lyricsNote = ""; return }
        lyricsNote = "Looking for lyrics…"; let g = generation
        Task { @MainActor in
            do {
                let l = try await LyricsSource.fetch(title: t.title, artist: t.artist, duration: t.duration)
                guard g == generation else { return }
                lyrics = l ?? Lyrics(); lyricsNote = l == nil ? "No synced lyrics for this song" : l!.exact ? "Lyrics timed word by word" : "Lyrics timed by line, words estimated"
            } catch { if g == generation { lyricsNote = "Could not reach the lyrics service" } }
        }
    }
    private func setArtwork(_ image: CGImage?) { artwork = image; if let image, let c = Palette.pick(image) { colors = c } }

    func toggle() {
        if demo { anchor = position; anchorDate = Date(); playing.toggle() }
        else if let m = music { playing ? m.pause() : m.play(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.poll() } }
    }
    func next() { if !demo { music?.skipToNextItem() } }
    func previous() { if !demo { music?.skipToPreviousItem() } }
    func skip(_ s: Double) { seek(to: position + s) }
    func seek(to s: Double) {
        guard controllable else { return }
        let to = min(max(0, s), max(0, track.duration - 1)); anchor = to; anchorDate = Date(); settled = Date().addingTimeInterval(0.8)
        if !demo { music?.currentPlaybackTime = to }
    }
    func setDemo(_ on: Bool) {
        guard on != demo else { return }
        if on { stop() }
        clear(); demo = on
        guard on else { use(chosen); return }
        track = Track(title: "Midnight Demo", artist: "Afterglow", duration: 32); setArtwork(Palette.demoArt())
        let text = ["City lights are calling out my name", "Every star is falling through the rain", "We keep running, running through the night", "Till the morning paints the sky with fire"]
        let lrc = (0..<8).map { String(format: "[00:%05.2f] %@", Double($0) * 4 + 0.5, text[$0 % 4]) }.joined(separator: "\n")
        lyrics = Lyrics(phrases: LyricsSource.stage(LyricsSource.parseLRC(lrc, 32))); lyricsNote = "Built-in demo, no sound"; anchorDate = Date(); playing = true
    }
    func loopDemo() { if demo, position >= track.duration { anchor = 0; anchorDate = Date() } }
}

private extension Optional where Wrapped == URL {
    func asyncData() async -> Data? { guard let u = self, u.scheme == "https" else { return nil }; return try? await URLSession.shared.data(from: u).0 }
}
