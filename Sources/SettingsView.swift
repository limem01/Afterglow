import SwiftUI

/// The settings window. Every change shows at once in the main window.
struct SettingsView: View {
    @ObservedObject var s = Settings.shared
    @ObservedObject var player = Player.shared
    @ObservedObject var status = Status.shared
    @State private var tab = CommandLine.arguments.firstIndex(of: "--tab").flatMap { $0 + 1 < CommandLine.arguments.count ? Int(CommandLine.arguments[$0 + 1]) : nil } ?? 0

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(Array(tabs.enumerated()), id: \.offset) { n, t in
                    Button { tab = n } label: {
                        VStack(spacing: 4) { Image(systemName: t.1).font(.system(size: 17)).frame(height: 20); Text(t.0).font(.caption) }
                            .frame(maxWidth: .infinity).padding(.vertical, 7).contentShape(Rectangle())
                            .background(tab == n ? .white.opacity(0.12) : .clear, in: .rect(cornerRadius: 9)).foregroundStyle(tab == n ? .primary : .secondary)
                    }.buttonStyle(.plain).accessibilityAddTraits(tab == n ? .isSelected : [])
                }
            }.padding(.horizontal, 10)
            switch tab { case 1: page(edges); case 2: page(cover); case 3: page(lyrics); case 4: page(lock); case 5: page(general); default: page(looks) }
        }
        .padding(12).frame(width: 540, height: 560).preferredColorScheme(.dark)
    }
    private let tabs = [("Look", "sparkles"), ("Edges", "rectangle.dashed"), ("Cover", "square.stack"), ("Lyrics", "quote.bubble"), ("Lock Screen", "lock"), ("General", "gearshape")]
    private func page<V: View>(_ v: V) -> some View { Form { v }.formStyle(.grouped).scrollContentBackground(.hidden) }

    @ViewBuilder private var looks: some View {
        Section("Ready-made looks") { LookGrid() }
        Section("Background") {
            Picker("Style", selection: $s.style) { Text("Soft fades").tag(0); Text("Aurora").tag(1); Text("Liquid").tag(2); Text("Blurred cover").tag(3); Text("Black").tag(4) }
            slider("Light", $s.light, 0.3...2)
            slider("Colour strength", $s.vivid, 0...1.6)
            slider("Size", $s.spread, 0.6...1.6)
        }
        Section("Movement") {
            Toggle("Follow the beat", isOn: $s.beatSync)
            slider("Beat strength", $s.beat, 0...1.6)
            slider("Speed", $s.pace, 0.2...2)
        }
        Section("Colours") {
            Toggle("Take the colours from the album cover", isOn: $s.albumColors)
            if !s.albumColors {
                ColorPicker("First colour", selection: $s.custom1, supportsOpacity: false)
                ColorPicker("Second colour", selection: $s.custom2, supportsOpacity: false)
            }
        }
    }
    @ViewBuilder private var edges: some View {
        Section {
            Toggle("Light around the screen", isOn: $s.glowOn)
            Picker("Movement", selection: $s.edgeMove) {
                Text("Changes by itself").tag(-1); Text("Chase").tag(0); Text("Ribbon").tag(1); Text("Side to side").tag(2); Text("Tide").tag(3)
            }
        }
        Section {
            slider("Brightness", $s.edgeBright, 0.1...1); slider("Thickness", $s.thickness, 5...40); slider("Softness", $s.glow, 0...1)
            Toggle("Trace around the notch", isOn: $s.wrapNotch)
        }
    }
    @ViewBuilder private var cover: some View {
        Section { Toggle("Show the album cover", isOn: $s.showCover) }
        Section { slider("Size", $s.coverSize, 0.6...1.15); slider("Round corners", $s.corner, 0...1); slider("Move with the beat", $s.bounce, 0...3) }
    }
    @ViewBuilder private var lyrics: some View {
        Section {
            Toggle("Show lyrics", isOn: $s.lyricsOn)
            Toggle("Show the next line", isOn: $s.nextLine)
        }
        Section {
            Picker("Font", selection: $s.lyricFont) { Text("Rounded").tag(0); Text("Classic").tag(1); Text("Serif").tag(2); Text("Typewriter").tag(3) }
            slider("Size", $s.lyricSize, 32...100)
            Toggle("Use the album's colours", isOn: $s.lyricAlbum)
            Toggle("Add icons to some words", isOn: $s.icons)
        }
        Section {
            Stepper("Timing: \(s.nudge, specifier: "%+.1f") s", value: $s.nudge, in: -3...3, step: 0.1)
            if !player.lyricsNote.isEmpty { note(player.lyricsNote) }
        }
    }
    @ViewBuilder private var lock: some View {
        Section {
            Toggle("Start by itself when the screen locks", isOn: $s.lockScreen)
            Picker("Show", selection: $s.lockStyle) { Text("Everything").tag(0); Text("Edge light and lyrics").tag(1) }
            if s.lockStyle == 0 { Toggle("Show the time", isOn: $s.lockClock) }
            Toggle("Keep the screen on while music plays", isOn: $s.lockAwake)
            if KeyLight.available { Toggle("Turn off the keyboard light", isOn: $s.keysDark) }
        } footer: { note("The play, next and volume keys work without leaving the show. Touch the trackpad or any other key to unlock. It starts when music plays.") }
        Section { Button("Preview") { AppMain.shared?.previewLock() } }
        if !LockSpace.available { note("This version of macOS does not let Afterglow draw on the lock screen.") }
    }
    @ViewBuilder private var general: some View {
        Section {
            Toggle("Show the effects over my desktop too", isOn: $s.onDesktop)
        } footer: { note("Off: when you unlock, everything stops and your Mac is as usual. Open Afterglow to see the show.") }
        Section { LoginToggle(); Toggle("Keep the screen on while music plays", isOn: $s.keepAwake) }
        Section { Toggle("Play the demo", isOn: Binding(get: { player.demo }, set: { player.setDemo($0) })); if !status.audio.isEmpty { note(status.audio) } }
        Section { Button("Show the welcome screen") { s.showWelcome = true; AppMain.shared?.showStage() }; Button("Reset all settings", role: .destructive) { s.reset() } }
    }
    private func note(_ t: String) -> some View { Text(t).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    private func slider(_ n: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View { LabeledContent(n) { Slider(value: v, in: r).frame(width: 240).accessibilityLabel(n) } }
}

struct LookGrid: View {
    @ObservedObject var s = Settings.shared
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(Look.all) { l in
                let on = s.matches(l)
                Button { s.apply(l) } label: {
                    Label(l.name, systemImage: l.icon).frame(maxWidth: .infinity).padding(.vertical, 9).contentShape(Rectangle())
                        .background(on ? Color.accentColor.opacity(0.45) : .white.opacity(0.07), in: .rect(cornerRadius: 8))
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct LoginToggle: View {
    @State private var on = Login.on
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Open Afterglow when I log in", isOn: Binding(get: { on }, set: { problem = Login.set($0); on = Login.on }))
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
        }
    }
}

/// The small panel under the menu bar icon.
struct QuickView: View {
    @ObservedObject var s = Settings.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LookGrid()
            Toggle("Light around the screen", isOn: $s.glowOn)
            Toggle("Lyrics", isOn: $s.lyricsOn)
            Toggle("Start on the lock screen", isOn: $s.lockScreen)
            Toggle("Over my desktop too", isOn: $s.onDesktop)
            Divider()
            HStack {
                Button("Open Afterglow") { AppMain.shared?.showStage() }
                Button("Settings…") { AppMain.shared?.openSettings() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .toggleStyle(.switch).controlSize(.small).padding(16).frame(width: 340)
    }
}

/// Shown the first time Afterglow opens.
struct WelcomeView: View {
    @ObservedObject var s = Settings.shared
    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76, height: 76)
            VStack(spacing: 5) {
                Text("Welcome to Afterglow").font(.title.bold())
                Text("Play a song in Spotify or Apple Music and your screen follows it.").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 12) {
                option("Start by itself on the lock screen", "Lock your Mac while music plays and the show appears. Unlock and it stops.", $s.lockScreen)
                option("Keep the locked screen on while music plays", "Uses more battery. Stops when the music does.", $s.lockAwake).disabled(!s.lockScreen)
                LoginToggle()
            }
            .toggleStyle(.switch).padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.06), in: .rect(cornerRadius: 12))
            Text("macOS will ask for two permissions: to read the current song, and to hear the music so the lights follow the beat. No sound is recorded or sent. The song's title and artist are sent to lrclib.net to find its lyrics.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("Start") { s.welcomed = true; s.showWelcome = false }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
        }
        .padding(24).frame(width: 460).foregroundStyle(.white).background(Color(white: 0.11), in: .rect(cornerRadius: 18)).toggleStyle(.switch)
    }
    private func option(_ t: String, _ d: String, _ v: Binding<Bool>) -> some View {
        Toggle(isOn: v) { VStack(alignment: .leading, spacing: 1) { Text(t); Text(d).font(.caption).foregroundStyle(.secondary) } }
    }
}
