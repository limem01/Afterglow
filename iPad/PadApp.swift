import SwiftUI

@main
struct AfterglowPad: App {
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup { PadView().preferredColorScheme(.dark) }
            .onChange(of: phase) { _, p in
                if p == .background { Player.shared.pauseAll(); Engine.shared.run(false) }
                if p == .active { Engine.shared.run(true); if Settings.shared.welcomed { Player.shared.resume() } }
            }
    }
}

/// Draws every frame: one clock for the beat, the lights, the cover and the words.
final class Engine: NSObject {
    static let shared = Engine()
    let cover = EffectView(.cover), glow = EffectView(.glow)
    private let settings = Settings.shared, player = Player.shared, frame = Frame.shared
    private var link: CADisplayLink?, last = 0.0, clock = BeatClock(), director = Director(), songTime = 0.0
    private var energy: Float = 0, bass: Float = 0, punch: Float = 0.5, colors = Palette.fallback

    func run(_ on: Bool) {
        link?.invalidate(); link = nil
        guard on else { return }
        link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120); link?.add(to: .main, forMode: .common)
    }
    /// With --probe, prints how evenly the frames come and how long each takes to prepare.
    private let probing = CommandLine.arguments.contains("--probe")
    private var gaps: [Double] = [], work: [Double] = [], lastStart = 0.0
    private func probe(_ start: Double) {
        if lastStart > 0 { gaps.append((start - lastStart) * 1000); work.append((CACurrentMediaTime() - start) * 1000) }
        lastStart = start
        guard gaps.reduce(0, +) > 3000 else { return }
        let g = gaps.sorted(), w = work.sorted(), n = g.count
        print(String(format: "probe frames %d gap ms %.1f / %.1f / %.1f over 40 ms: %d  work ms %.2f / %.2f / %.2f", n, g[n / 2], g[n * 99 / 100], g[n - 1], g.filter { $0 > 40 }.count, w[n / 2], w[n * 99 / 100], w[n - 1])); fflush(stdout)
        gaps = []; work = []
    }
    @objc private func tick(_ l: CADisplayLink) {
        let began = CACurrentMediaTime(); defer { if probing { probe(began) } }
        let now = l.targetTimestamp; guard now > last else { return }
        let step = min(now - last, 0.1), dt = Float(step); last = now
        player.loopDemo()
        let live = player.playing
        var tempo = Tempo(period: player.demo ? 0.5 : 0.75, anchor: 0, confidence: player.demo ? 1 : 0), levels = Levels(bass: 0.45, loud: 0.6, high: 0.3)
        if settings.beatSync {
            if let (b, at) = player.beam { tempo = Tempo(period: max(b.period, 0.2), anchor: at - b.anchorAgo, confidence: b.confidence); levels = Levels(bass: b.bass, loud: b.loud, high: b.high) }
            else if player.ear.running, player.ear.quiet < 3 { tempo = player.ear.tempo; levels = player.ear.levels }
        }
        clock.advance(to: now, dt: step, tempo: tempo)
        energy += ((live ? levels.loud : 0.2) - energy) * (1 - exp(-dt / 0.25)); bass += (levels.bass - bass) * (1 - exp(-dt / 0.07)); punch += (levels.bass - punch) * (1 - exp(-dt / 1.5))
        let trust = Float(clock.trust), strength = Float(settings.beat)
        let pulse = strength * (trust * Float(clock.pulse) * min(1, 0.55 + 0.75 * punch) + (1 - trust) * bass * 0.7)

        var u = frame.uniforms
        u.intensity += ((live ? 1 : 0) - u.intensity) * (1 - exp(-dt / 0.35))
        u.pulse = pulse * u.intensity; u.energy = energy; u.bass = bass * strength * u.intensity
        u.thickness = Float(settings.thickness); u.glow = Float(settings.glow); u.edgeBright = Float(settings.edgeBright)
        u.light = Float(settings.light); u.style = Float(settings.style); u.sat = Float(settings.vivid); u.spread = Float(settings.spread)
        u.coverSize = Float(settings.coverSize); u.corner = Float(settings.corner); u.bounce = Float(settings.bounce)
        let a = settings.custom1.vector, b = settings.custom2.vector, want = settings.albumColors ? player.colors : [a, b, a, b], fade = 1 - exp(-dt / 0.6)
        for i in 0..<4 { colors[i] += (want[i] - colors[i]) * fade }
        u.c = (colors[0], colors[1], colors[2], colors[3])
        let sung = live ? player.lyrics.word(at: songTime + settings.nudge) : nil
        u.voice += ((sung.map { songTime + settings.nudge - $0.start < 0.28 } == true ? 1 : 0) - u.voice) * (1 - exp(-dt / 0.16))
        director.pace = Float(settings.pace); director.strength = strength; director.only = Director.Move(rawValue: settings.edgeMove)
        director.update(&u, dt: dt, beat: Int(clock.beat), seconds: 1 / max(clock.rate, 0.5), live: live, punch: punch)
        frame.uniforms = u; frame.pulse = Double(u.pulse); frame.colors = colors; frame.hue = u.hue
        frame.crowd += ((frame.buttons ? 1 : 0) - frame.crowd) * (1 - exp(-step / 0.2))

        let error = player.position - songTime - step
        songTime += abs(error) > 0.75 ? step + error : step + error * (1 - exp(-step / 0.5))
        let size = cover.bounds.size, place = CGRect(origin: .zero, size: size)
        if size.width > 0 { if frame.stage != place { frame.stage = place }; frame.lyricScale = min(1, size.width / 1050) }
        if live { frame.lyricTime = songTime + settings.nudge }
        cover.render(dt); if settings.glowOn, u.intensity > 0.01 { glow.isHidden = false; glow.render(dt) } else { glow.isHidden = true }
    }
}

struct PadView: View {
    @ObservedObject var player = Player.shared
    @ObservedObject var settings = Settings.shared
    @State private var controls = true
    @State private var showSettings = false
    @State private var dragging = false
    @State private var tall = true
    @State private var lastTouch = Date()
    private let clock = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black
            CoverView(view: Engine.shared.cover)
            CoverView(view: Engine.shared.glow).allowsHitTesting(false)
            if player.playing, settings.lyricsOn { LyricsView().allowsHitTesting(false) }
            Color.clear.contentShape(Rectangle()).onTapGesture { lastTouch = Date(); withAnimation { controls.toggle() } }
            VStack(spacing: 12) {
                Spacer()
                if !player.note.isEmpty { Text(player.note).font(.callout).padding(.horizontal, 16).padding(.vertical, 10).background(.black.opacity(0.6), in: .capsule).allowsHitTesting(false) }
                if controls { buttons }
            }
            .foregroundStyle(.white).padding(.bottom, 26).padding(.horizontal, 24)
            if !settings.welcomed || settings.showWelcome { Color.black.opacity(0.6); PadWelcome() }
        }
        .onGeometryChange(for: Bool.self) { $0.size.height > 800 } action: { tall = $0 }
        .ignoresSafeArea().statusBarHidden().persistentSystemOverlays(controls ? .automatic : .hidden)
        .sheet(isPresented: $showSettings) { PadSettings() }
        .onChange(of: controls, initial: true) { Frame.shared.buttons = controls }
        .onChange(of: player.playing, initial: true) { UIApplication.shared.isIdleTimerDisabled = player.playing }
        .onChange(of: settings.source) { player.use(PadSource(rawValue: settings.source) ?? .music) }
        .onReceive(clock) { _ in if controls, player.playing, !dragging, !showSettings, Date().timeIntervalSince(lastTouch) > 4 { withAnimation(.easeOut(duration: 0.6)) { controls = false } } }
        .onAppear {
            if CommandLine.arguments.contains("--demo") { settings.welcomed = true; player.setDemo(true) }
            if CommandLine.arguments.contains("--settings") { showSettings = true }
        }
    }
    private var buttons: some View {
        VStack(spacing: 12) {
            if !player.track.title.isEmpty {
                Group {
                    if tall { VStack(spacing: 2) { Text(player.track.title).font(.title3.bold()); Text(player.track.artist).font(.callout).opacity(0.75) } }
                    else { Text(player.track.title).bold() + Text("  " + player.track.artist).foregroundStyle(.white.opacity(0.75)) }       // one line on a small iPad held sideways, clear of the lyrics
                }.lineLimit(1).shadow(radius: 6).allowsHitTesting(false)
            }
            HStack(spacing: 16) {
                if player.controllable, !player.track.title.isEmpty {
                    round("backward.fill", "Previous song", player.previous)
                    round(player.playing ? "pause.fill" : "play.fill", "Play or pause", player.toggle)
                    round("forward.fill", "Next song", player.next)
                }
                round("slider.horizontal.3", "Settings") { showSettings = true }
            }
            if player.controllable, player.track.duration > 0 { SeekLine(dragging: $dragging) { lastTouch = Date() } }
        }
    }
    private func round(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button { lastTouch = Date(); action() } label: { Image(systemName: icon).font(.system(size: 18, weight: .semibold)).frame(width: 52, height: 52).background(.ultraThinMaterial, in: .circle) }
            .buttonStyle(.plain).accessibilityLabel(name)
    }
}

struct SourceList: View {
    @ObservedObject var s = Settings.shared
    var body: some View {
        ForEach(PadSource.allCases) { p in
            Button { s.source = p.rawValue } label: {
                HStack(spacing: 14) {
                    Image(systemName: p.icon).font(.title3).frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) { Text(p.name).font(.headline); Text(p.about).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    Spacer(minLength: 8)
                    Image(systemName: s.source == p.rawValue ? "checkmark.circle.fill" : "circle").foregroundStyle(s.source == p.rawValue ? Color.accentColor : .secondary)
                }.multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(s.source == p.rawValue ? .isSelected : [])
        }
    }
}

struct PadWelcome: View {
    @ObservedObject var s = Settings.shared
    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) { Text("Welcome to Afterglow").font(.title.bold()); Text("Where is your music playing?").foregroundStyle(.secondary) }
            VStack(spacing: 16) { SourceList() }.padding(18).background(.white.opacity(0.06), in: .rect(cornerRadius: 16))
            Text("The sound is only used to follow the beat and recognise the song. It is never recorded. The song's title and artist are sent to lrclib.net to find its lyrics.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack(spacing: 14) {
                Button("See the demo") { finish(); Player.shared.setDemo(true) }.buttonStyle(.bordered)
                Button("Start") { finish(); Player.shared.setDemo(false); Player.shared.use(PadSource(rawValue: s.source) ?? .music) }.buttonStyle(.borderedProminent)
            }.controlSize(.large)
        }
        .padding(28).frame(maxWidth: 520).foregroundStyle(.white).background(Color(white: 0.11), in: .rect(cornerRadius: 26)).padding(20)
    }
    private func finish() { s.welcomed = true; s.showWelcome = false }
}

struct PadSettings: View {
    @ObservedObject var s = Settings.shared
    @ObservedObject var player = Player.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("Looks") { LookGrid() }
                Section("Where the music plays") { SourceList(); Toggle("Play the demo", isOn: Binding(get: { player.demo }, set: { player.setDemo($0) })) }
                Section("Background") {
                    Picker("Style", selection: $s.style) { Text("Soft fades").tag(0); Text("Aurora").tag(1); Text("Liquid").tag(2); Text("Blurred cover").tag(3); Text("Black").tag(4) }
                    slider("Light", $s.light, 0.3...2); slider("Colour strength", $s.vivid, 0...1.6); slider("Size", $s.spread, 0.6...1.6)
                    Toggle("Take the colours from the cover", isOn: $s.albumColors)
                    if !s.albumColors { ColorPicker("First colour", selection: $s.custom1, supportsOpacity: false); ColorPicker("Second colour", selection: $s.custom2, supportsOpacity: false) }
                }
                Section("Movement") { Toggle("Follow the beat", isOn: $s.beatSync); slider("Beat strength", $s.beat, 0...1.6); slider("Speed", $s.pace, 0.2...2) }
                Section("Edge light") {
                    Toggle("Light around the screen", isOn: $s.glowOn)
                    Picker("Movement", selection: $s.edgeMove) { Text("Changes by itself").tag(-1); Text("Chase").tag(0); Text("Ribbon").tag(1); Text("Side to side").tag(2); Text("Tide").tag(3) }
                    slider("Brightness", $s.edgeBright, 0.1...1); slider("Thickness", $s.thickness, 5...40); slider("Softness", $s.glow, 0...1)
                }
                Section("Cover") { Toggle("Show the album cover", isOn: $s.showCover); slider("Size", $s.coverSize, 0.6...1.15); slider("Round corners", $s.corner, 0...1); slider("Move with the beat", $s.bounce, 0...3) }
                Section {
                    Toggle("Show lyrics", isOn: $s.lyricsOn); Toggle("Show the next line", isOn: $s.nextLine); Toggle("Use the album's colours", isOn: $s.lyricAlbum)
                    Picker("Font", selection: $s.lyricFont) { Text("Rounded").tag(0); Text("Classic").tag(1); Text("Serif").tag(2); Text("Typewriter").tag(3) }
                    slider("Size", $s.lyricSize, 32...100)
                    Stepper("Timing: \(s.nudge, specifier: "%+.1f") s", value: $s.nudge, in: -3...3, step: 0.1)
                } header: { Text("Lyrics") } footer: { Text(player.lyricsNote) }
                Section { Button("Reset all settings", role: .destructive) { s.reset() } }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() } }
        }.preferredColorScheme(.dark)
    }
    private func slider(_ n: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View { LabeledContent(n) { Slider(value: v, in: r).frame(width: 260).accessibilityLabel(n) } }
}
