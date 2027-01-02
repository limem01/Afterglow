import SwiftUI
import Combine

final class Status: ObservableObject { static let shared = Status(); @Published var audio = ""; @Published var deaf = false }

/// Places windows in a system space drawn above the lock screen. This uses private macOS calls;
/// if a future macOS removes them, everything else keeps working.
enum LockSpace {
    private typealias Main = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Level = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static func f<T>(_ n: String, _: T.Type) -> T? { dlsym(lib, n).map { unsafeBitCast($0, to: T.self) } }
    private static let space: (Int32, Int32, Add)? = {
        guard let main = f("SLSMainConnectionID", Main.self), let create = f("SLSSpaceCreate", Create.self),
              let level = f("SLSSpaceSetAbsoluteLevel", Level.self), let show = f("SLSShowSpaces", Show.self),
              let add = f("SLSSpaceAddWindowsAndRemoveFromSpaces", Add.self) else { return nil }
        let c = main(), s = create(c, 1, 0)
        guard s != 0 else { return nil }
        _ = level(c, s, 400); _ = show(c, [s] as CFArray)
        return (c, s, add)
    }()
    static var available: Bool { space != nil }
    /// Puts the space back above the lock screen in case macOS drew something over it.
    static func renew() {
        guard let (c, s, _) = space else { return }
        _ = f("SLSSpaceSetAbsoluteLevel", Level.self)?(c, s, 400); _ = f("SLSShowSpaces", Show.self)?(c, [s] as CFArray)
    }
    static func raise(_ w: NSWindow) { if let (c, s, add) = space { _ = add(c, s, [w.windowNumber] as CFArray, 7) } }
}

/// Hides the mouse pointer while the lock screen show runs. macOS lets only the front app do that,
/// unless its connection to the window server is marked with this private property.
enum Pointer {
    private(set) static var hidden = false
    private static let ready: Bool = {
        typealias Main = @convention(c) () -> Int32
        typealias Mark = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
        guard let m = dlsym(lib, "SLSMainConnectionID"), let s = dlsym(lib, "SLSSetConnectionProperty") else { return false }
        let c = unsafeBitCast(m, to: Main.self)()
        return unsafeBitCast(s, to: Mark.self)(c, c, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
    }()
    /// macOS counts hides and shows, so each change is made exactly once.
    static func hide(_ on: Bool) {
        guard on != hidden, !on || ready else { return }
        if (on ? CGDisplayHideCursor(CGMainDisplayID()) : CGDisplayShowCursor(CGMainDisplayID())) == .success { hidden = on }
    }
}

@main
final class AppMain: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static func main() {
        if CommandLine.arguments.contains("--login-check") {
            let was = Login.on, a = Login.set(true), on = Login.on, b = Login.set(was)
            print("open at login: was \(was), after turning on \(on), restored \(Login.on == was)", a ?? "", b ?? ""); return
        }
        let app = NSApplication.shared, d = AppMain()
        app.delegate = d
        withExtendedLifetime(d) { app.run() }
    }

    static weak var shared: AppMain?
    private var settingsWindow: NSWindow?, locks: [(NSPanel, EffectView)] = [], show = 0.0, lockFrames = 0
    private var keysNoted = 0, lockState = "", nextCheck = 0.0, checks = 0
    /// Tests only: a pretend last touch, so they work while someone is using the Mac.
    private var touched: Double?
    private let beamer = Beamer()
    /// The show stays when the music is paused from the keyboard, until someone touches the Mac.
    private var touch = Touch(), resting = false, restedSince = 0.0, playingFade: Float = 0
    private var preview: (began: Double, demo: Bool)?, bag = Set<AnyCancellable>()
    private let audio = AudioFollower(), settings = Settings.shared, player = Player.shared, frame = Frame.shared
    private var glows: [(NSPanel, EffectView)] = [], lyricsPanel: NSPanel?
    private let cover = EffectView(.cover)
    private var stage: NSWindow!, item: NSStatusItem!, popover = NSPopover()
    private var timer: Timer?, link: CADisplayLink?, last = 0.0, asleep = false
    private var clock = BeatClock(), songTime = 0.0, song = Track(), director = Director(), spoken = SIMD4<Float>(repeating: 1), spokenUntil = 0.0
    private var energy: Float = 0, bass: Float = 0, punch: Float = 0.5, colors = Palette.fallback
    private var probe: Probe?
    private var activity: NSObjectProtocol?, awake = false
    private var silentSince = Date(), nextStatus = 0.0, retryAudio = 0.0

    func applicationDidFinishLaunching(_ n: Notification) {
        AppMain.shared = self
        KeyLight.recover()
        probe = Probe(CommandLine.arguments); Probe.shared = probe
        // Opened by macOS at login: stay in the menu bar instead of putting a window in the way.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        NSApp.setActivationPolicy(.regular)
        buildMenu(); buildStage(visible: !atLogin); buildOverlays()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "Afterglow")
        item.button?.action = #selector(togglePopover); item.button?.target = self
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: QuickView())

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.buildOverlays() }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.asleep = true; self?.diary("display off") }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.asleep = false; self?.diary("display on"); self?.raiseShow() }
        let dn = DistributedNotificationCenter.default()
        let testing = CommandLine.arguments.contains("--test-settings")   // tests pretend to lock, without other apps noticing
        if testing { dn.addObserver(forName: .init("local.afterglow.test.pause"), object: nil, queue: .main) { [weak self] _ in self?.player.toggle() } }
        if testing { touched = CACurrentMediaTime(); dn.addObserver(forName: .init("local.afterglow.test.touch"), object: nil, queue: .main) { [weak self] _ in self?.touched = CACurrentMediaTime() } }
        dn.addObserver(forName: .init(testing ? "local.afterglow.test.lock" : "com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.preview = nil; self?.lockFrames = 0; self?.touch.reset(); self?.frame.locked = true; self?.diary("locked"); self?.raiseShow() }
        dn.addObserver(forName: .init(testing ? "local.afterglow.test.unlock" : "com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.diary("unlocked after \(self?.lockFrames ?? 0) frames of the show"); self?.frame.locked = false; Pointer.hide(false); KeyLight.turnOff(false); self?.stepAside() }

        if CommandLine.arguments.contains("--demo") { player.setDemo(true) }
        // The first permission question waits until the welcome screen has explained it.
        if probe != nil { player.start() } else {
            settings.$welcomed.filter { $0 }.first().sink { [weak self] _ in self?.player.start() }.store(in: &bag)
        }
        if CommandLine.arguments.contains("--settings") { openSettings() }
        if CommandLine.arguments.contains("--lock-preview") { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.previewLock() } }
        director.tour = CommandLine.arguments.contains("--tour")
        if probe?.full == true { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in stage.toggleFullScreen(nil) } }
        // The display link gives one tick per screen refresh. If it stops, as it may while locked, the timer carries on.
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            let now = CACurrentMediaTime()
            if let self, now - self.last > 0.06 { self.tick(now) }
        }
        RunLoop.main.add(t, forMode: .common); timer = t
        NSApp.activate()
    }
    func applicationWillTerminate(_ n: Notification) { Pointer.hide(false); KeyLight.recover(); audio.stop() }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { showStage(); return true }

    // MARK: Windows
    func showStage() { popover.close(); stage.makeKeyAndOrderFront(nil); NSApp.activate() }
    @objc func openSettings() {
        popover.close()
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 560), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Afterglow Settings"; w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: SettingsView())
            // Also usable on top of the full-screen show.
            w.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]; w.center(); settingsWindow = w
        }
        settingsWindow?.makeKeyAndOrderFront(nil); NSApp.activate()
    }
    @objc private func openWelcome() { settings.showWelcome = true; showStage() }
    private func raiseShow() {
        guard frame.locked else { return }
        LockSpace.renew()
        for p in locks.map(\.0) + glows.map(\.0) + [lyricsPanel].compactMap({ $0 }) { p.orderFrontRegardless(); LockSpace.raise(p) }
    }
    /// While locked: notes every change and why, and every few seconds makes sure the show is still on top.
    private func watchLock(_ now: Double, live: Bool, idle: Double) {
        guard frame.locked, preview == nil else { lockState = ""; nextCheck = now + 5; return }
        let state = !settings.lockScreen ? "turned off" : resting ? "showing, music paused" : !live ? "waiting, no music playing" : idle > 3 ? "showing" : "aside, Mac was touched"
        if state != lockState { lockState = state; Diary.note(state) }
        if touch.mediaKeys != keysNoted { keysNoted = touch.mediaKeys; Diary.note("media key, \(state)") }
        guard now > nextCheck else { return }
        nextCheck = now + 5; checks += 1
        if show > 0.9 { raiseShow() }
        KeyLight.keepOff()
        if checks % 6 == 0 { Diary.note("still \(state), \(lockFrames) frames, strength \(String(format: "%.2f", show)), on screen \(locks.first?.0.occlusionState.contains(.visible) == true), awake \(awake)") }
    }
    /// After unlocking, the Mac belongs to its user: leave full screen and close the show.
    private func stepAside() {
        guard !settings.onDesktop, stage.styleMask.contains(.fullScreen) else { return }
        var token: NSObjectProtocol?
        token = NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: stage, queue: .main) { [weak self] _ in
            token.map(NotificationCenter.default.removeObserver); self?.stage.orderOut(nil)
        }
        stage.toggleFullScreen(nil)
    }
    private func diary(_ s: String) { if frame.locked || s == "locked" { Diary.note("\(s), playing \(player.playing), on \(settings.lockScreen), style \(settings.lockStyle), available \(LockSpace.available)") } }

    /// Shows for a few seconds what the lock screen will look like, without locking anything.
    func previewLock() {
        guard !frame.locked else { return }
        let borrow = !player.playing
        if borrow { player.setDemo(true) }
        preview = (CACurrentMediaTime(), borrow); frame.locked = true
    }
    private func endPreview() {
        guard let p = preview else { return }
        preview = nil; frame.locked = false
        if p.demo { player.setDemo(false) }
    }

    private func buildStage(visible: Bool) {
        stage = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 690),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        stage.title = "Afterglow"; stage.titleVisibility = .hidden; stage.titlebarAppearsTransparent = true
        stage.backgroundColor = .black; stage.isReleasedWhenClosed = false; stage.minSize = NSSize(width: 640, height: 440)
        stage.collectionBehavior = .fullScreenPrimary
        stage.contentView = NSHostingView(rootView: StageView(cover: cover))
        stage.center(); stage.setFrameAutosaveName("stage"); if visible { stage.makeKeyAndOrderFront(nil) }
    }
    private func overlay(_ s: NSScreen, _ v: NSView) -> NSPanel {
        let p = NSPanel(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.canBecomeVisibleWithoutLogin = true
        p.level = .screenSaver; p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = v; p.setFrame(s.frame, display: false); p.orderFrontRegardless()
        LockSpace.raise(p)
        return p
    }
    private func buildOverlays() {
        (glows + locks).forEach { $0.0.close() }; lyricsPanel?.close()
        link?.invalidate()
        link = NSScreen.screens.first?.displayLink(target: self, selector: #selector(linked(_:)))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
        // From back to front: the lock screen show, the edge light, the words.
        locks = NSScreen.screens.map { s in let v = EffectView(.cover), p = overlay(s, v); p.alphaValue = 0; return (p, v) }
        glows = NSScreen.screens.map { s in let v = EffectView(.glow); return (overlay(s, v), v) }
        if let s = NSScreen.screens.first { lyricsPanel = overlay(s, NSHostingView(rootView: LyricsView())); lyricsPanel?.alphaValue = 0 }
    }
    private func buildMenu() {
        let bar = NSMenu()
        func sub(_ t: String, _ items: [NSMenuItem]) { let i = NSMenuItem(), m = NSMenu(title: t); items.forEach(m.addItem); i.submenu = m; bar.addItem(i) }
        let full = NSMenuItem(title: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f"); full.keyEquivalentModifierMask = [.command, .control]
        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","); prefs.target = self
        let hello = NSMenuItem(title: "Welcome Screen", action: #selector(openWelcome), keyEquivalent: ""); hello.target = self
        sub("Afterglow", [NSMenuItem(title: "About Afterglow", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""), prefs, hello, .separator(), NSMenuItem(title: "Quit Afterglow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")])
        let play = NSMenuItem(title: "Play or Pause", action: #selector(playPause), keyEquivalent: "p"); play.target = self
        sub("Playback", [play])
        sub("Window", [NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"), full])
        NSApp.mainMenu = bar
    }
    @objc private func playPause() { player.toggle() }
    @objc private func togglePopover() {
        guard let b = item.button else { return }
        if popover.isShown { popover.close() } else { popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY); popover.contentViewController?.view.window?.makeKey() }
    }

    // MARK: Every frame
    @objc private func linked(_ l: CADisplayLink) { tick(l.targetTimestamp) }

    /// `now` is when this frame reaches the screen, on the same clock as the audio.
    private func tick(_ now: Double) {
        guard now > last else { return }
        let began = CACurrentMediaTime(), step = min(now - last, 0.1), dt = Float(step)
        let gap = now - last; last = now
        player.loopDemo()
        let live = player.playing
        // With nothing to show, stop listening to the sound and rest; the slow timer notices when that changes.
        let onStage = stage.isVisible && !stage.isMiniaturized && stage.occlusionState.contains(.visible)
        let full = onStage && stage.styleMask.contains(.fullScreen)
        beamer.run(settings.beam)
        let needed = beamer.connected || probe != nil || onStage || settings.onDesktop || (frame.locked && (settings.lockScreen || preview != nil))
        if link?.isPaused == needed { link?.isPaused = !needed }
        let wantAudio = (live && needed && !player.demo && settings.beatSync && !asleep) || probe?.listen == true
        if wantAudio != audio.running {
            if !wantAudio { audio.stop() } else if now > retryAudio { retryAudio = now + 2; audio.start(); silentSince = Date() }
        }
        updateActivity(live || (resting && now - restedSince < 300))     // a paused show keeps the screen on for five minutes
        if now > nextStatus { nextStatus = now + 1; updateStatus(Date()) }
        if player.track != song { song = player.track; audio.newSong() }
        guard !asleep else { return }

        // One clock: beat position, delayed to match when the speakers actually play the sound.
        let hearing = wantAudio && audio.hearing, heard = now - audio.latency
        let tempo = hearing ? audio.tempo : Tempo(period: player.demo ? 0.5 : 0.75, anchor: 0, confidence: player.demo ? 1 : 0)
        clock.advance(to: heard, dt: step, tempo: tempo)
        let levels = hearing ? audio.levels : Levels(bass: 0.45, loud: 0.6, high: 0.3)
        let k = 1 - exp(-dt / 0.25)
        energy += ((live ? levels.loud : 0.2) - energy) * k
        bass += (levels.bass - bass) * (1 - exp(-dt / 0.05))
        punch += (levels.bass - punch) * (1 - exp(-dt / 1.5))
        // With a clear beat the pulse is locked to it; without one it breathes with the bass.
        let trust = Float(clock.trust)
        let strength = Float(settings.beat)
        let pulse = strength * (trust * Float(clock.pulse) * min(1, 0.55 + 0.75 * punch) + (1 - trust) * bass * 0.7)

        var u = frame.uniforms
        playingFade += ((live ? 1 : 0) - playingFade) * (1 - exp(-dt / 0.35))
        u.intensity += ((live ? 1 : resting ? 0.4 : 0) - u.intensity) * (1 - exp(-dt / 0.35))
        u.pulse = pulse * u.intensity * playingFade; u.energy = energy
        u.thickness = Float(settings.thickness); u.glow = Float(settings.glow); u.wrapNotch = settings.wrapNotch ? 1 : 0
        let a = settings.custom1.vector, b = settings.custom2.vector
        let want = settings.albumColors ? player.colors : [a, b, a, b], fade = 1 - exp(-dt / 0.6)
        let lend: Float = now < spokenUntil ? 0.6 : 0
        for i in 0..<4 { colors[i] += (want[i] + (spoken - want[i]) * (i % 2 == 0 ? lend : lend * 0.35) - colors[i]) * fade }
        u.c = (colors[0], colors[1], colors[2], colors[3])
        u.bass = bass * strength * u.intensity * playingFade; u.edgeBright = Float(settings.edgeBright)
        u.light = Float(settings.light); u.style = Float(settings.style); u.sat = Float(settings.vivid); u.spread = Float(settings.spread)
        u.coverSize = Float(settings.coverSize); u.corner = Float(settings.corner); u.bounce = Float(settings.bounce)
        director.pace = Float(settings.pace); director.strength = strength; director.only = Director.Move(rawValue: settings.edgeMove)
        // The singing moves the light too: each word gives a soft swell, and words like "fire" or "ocean" lend it their colour.
        let sung = live ? player.lyrics.word(at: songTime + settings.nudge) : nil
        u.voice += ((sung.map { songTime + settings.nudge - $0.start < 0.28 } == true ? 1 : 0) - u.voice) * (1 - exp(-dt / 0.16))
        if let sung, let c = wordColors[sung.text.lowercased().trimmingCharacters(in: .punctuationCharacters)] { spoken = c; spokenUntil = now + 4 }
        director.update(&u, dt: dt, beat: Int(clock.beat), seconds: 1 / max(clock.rate, 0.5), live: live, punch: punch)
        beamer.send(now, art: player.artwork) {
            let t = player.track, l = levels, clear = hearing && live
            return Beam(title: t.title, artist: t.artist, duration: t.duration, position: player.position - (hearing ? audio.latency : 0) + settings.nudge, playing: live,
                        period: clear ? tempo.period : 0.5, anchorAgo: clear ? heard - tempo.anchor : 0, confidence: clear || player.demo ? tempo.confidence : 0, bass: l.bass, loud: l.loud, high: l.high)
        }
        frame.uniforms = u; frame.pulse = Double(u.pulse)
        frame.crowd += ((frame.buttons ? 1 : 0) - frame.crowd) * (1 - exp(-step / 0.2))
        frame.colors = colors; frame.hue = u.hue

        // On the lock screen the show steps aside while someone uses the mouse or keyboard, so the password field is never in the way.
        let hands = touch.idle(), idle = touched.map { now - $0 } ?? hands
        if let p = preview { if now - p.began > 12 || (now - p.began > 1.5 && idle < 0.4) { endPreview() } }
        let paused = frame.locked && !live && preview == nil && settings.lockScreen && idle > 3 && (resting || show > 0.5)
        if paused, !resting { restedSince = now }
        resting = paused
        let calm = (frame.locked && live && (preview != nil || (settings.lockScreen && idle > 3))) || resting
        watchLock(now, live: live, idle: idle)
        KeyLight.turnOff(calm && preview == nil && settings.keysDark)
        let still = calm && idle > 5
        if still != Pointer.hidden { Pointer.hide(still); if still { diary("pointer hidden \(Pointer.hidden)") } }
        show += ((calm ? 1 : 0) - show) * (1 - exp(-step / (calm ? 0.6 : 0.12)))
        if !frame.locked { show = 0 } else if show < 0.004 { show = 0 } else if show > 0.996 { show = 1 }
        let whole = frame.locked && settings.lockStyle == 0
        for (p, v) in locks { let a = whole ? show : 0; if a > 0 { v.render(dt); lockFrames += 1 }; if p.alphaValue != a { p.alphaValue = a } }

        let edge: Double = frame.locked ? show : full || settings.onDesktop ? 1 : 0
        let showGlow = settings.glowOn && edge > 0 && u.intensity > 0.01
        for (p, v) in glows { if showGlow { v.render(dt) }; let a = showGlow ? edge : 0; if p.alphaValue != a { p.alphaValue = a } }

        // The song position is polled, so follow it by bending speed rather than jumping.
        let target = player.position - (hearing ? audio.latency : 0), error = target - songTime - step
        songTime += abs(error) > 0.75 ? step + error : step + error * (1 - exp(-step / 0.5))
        let words = settings.lyricsOn && !player.lyrics.phrases.isEmpty && (settings.welcomed || probe != nil) && !settings.showWelcome
        let showLyrics = frame.locked ? show > 0 && (words || (whole && settings.lockClock)) : live && words && (full || settings.onDesktop || (onStage && NSApp.isActive))
        if let p = lyricsPanel {
            let a = !showLyrics ? 0 : frame.locked ? show : 1
            if p.alphaValue != a { p.alphaValue = a }
            if showLyrics { frame.lyricTime = songTime + settings.nudge }
        }
        var place: CGRect?
        if whole, let s = lyricsPanel?.frame { place = CGRect(origin: .zero, size: s.size) }
        else if onStage, !frame.locked, let s = lyricsPanel?.frame, stage.screen?.frame == s { place = CGRect(x: stage.frame.minX - s.minX, y: s.maxY - stage.frame.maxY, width: stage.frame.width, height: stage.frame.height) }
        if frame.stage != place { frame.stage = place }
        if onStage, !frame.locked { cover.render(dt) }
        probe?.note(gap: gap, work: CACurrentMediaTime() - began, clock: clock, pulse: Double(u.pulse), song: songTime, audio: audio, scenes: director.log)
    }

    private func updateStatus(_ now: Date) {
        var s = ""
        if audio.hearing { silentSince = now }
        if let p = audio.problem { s = "Using a steady pulse. " + p }
        else if audio.running, now.timeIntervalSince(silentSince) > 4 {
            s = "Cannot hear the music, so the lights use a steady pulse. Allow Afterglow in System Settings > Privacy & Security > Screen & System Audio Recording."
        } else if audio.running, audio.hearing { let t = audio.tempo; s = t.confidence > 0.25 ? "Locked to the beat at \(Int((60 / t.period).rounded())) BPM" : "Listening for the beat" }
        if Status.shared.audio != s { Status.shared.audio = s }
        let deaf = s.hasPrefix("Cannot") || audio.problem != nil
        if Status.shared.deaf != deaf { Status.shared.deaf = deaf }
    }

    private func updateActivity(_ live: Bool) {
        let wantAwake = live && (settings.keepAwake || (frame.locked && preview == nil && settings.lockScreen && settings.lockAwake))
        if live == (activity != nil), wantAwake == awake { return }
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
        awake = wantAwake
        if live { activity = ProcessInfo.processInfo.beginActivity(options: wantAwake ? [.userInitiatedAllowingIdleSystemSleep, .idleDisplaySleepDisabled] : .userInitiatedAllowingIdleSystemSleep, reason: "Showing music visuals") }
    }
}

/// `--probe <file> [--listen] [--fullscreen] [--seconds n]` measures what reaches the display, writes the result and quits.
final class Probe {
    static var shared: Probe?
    let listen: Bool, full: Bool
    private let path: String, seconds: Double, start = CACurrentMediaTime(), lock = NSLock()
    private var gaps: [Double] = [], works: [Double] = [], maxPulse = 0.0, back = 0, songBack = 0, last: (Double, Double, Double)?
    private var presented: [EffectView.Kind: [Double]] = [:], gpuTimes: [EffectView.Kind: [Double]] = [:], trace = "", nextTrace = 0.0
    init?(_ a: [String]) {
        guard let i = a.firstIndex(of: "--probe"), i + 1 < a.count else { return nil }
        path = a[i + 1]; listen = a.contains("--listen"); full = a.contains("--fullscreen")
        seconds = a.firstIndex(of: "--seconds").flatMap { $0 + 1 < a.count ? Double(a[$0 + 1]) : nil } ?? 20
    }
    private var measuring: Bool { CACurrentMediaTime() - start > 5 }
    func shown(_ k: EffectView.Kind, _ t: Double) { if measuring { lock.withLock { presented[k, default: []].append(t) } } }
    func gpu(_ k: EffectView.Kind, _ t: Double) { if measuring { lock.withLock { gpuTimes[k, default: []].append(t) } } }
    /// Presses, drags and releases the song line with real mouse events sent to our own window only.
    private var stepDone = 0
    private func drag(_ t: Double) {
        guard let w = NSApp.windows.first(where: { $0.title == "Afterglow" }) else { return }
        let r = SeekLine.place
        func send(_ type: NSEvent.EventType, _ x: Double) {
            let p = NSPoint(x: r.minX + r.width * x, y: (w.contentView?.bounds.height ?? 0) - r.midY)
            if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
        }
        let plan: [(Double, () -> Void)] = [
            (2.4, { [self] in trace += "line at \(r)\n  before \(Player.shared.position)\n"; send(.leftMouseDown, 0.2) }), (2.7, { send(.leftMouseDragged, 0.4) }), (3.0, { send(.leftMouseDragged, 0.6) }), (3.4, { send(.leftMouseUp, 0.6) }),
            (3.6, { [self] in trace += "  released at 60%: \(Player.shared.position / Player.shared.track.duration)\n" }),
            (6.6, { [self] in trace += "  three seconds later: \(Player.shared.position / Player.shared.track.duration)\n" })]
        if stepDone < plan.count, t > plan[stepDone].0 { plan[stepDone].1(); stepDone += 1 }
    }
    func note(gap: Double, work: Double, clock: BeatClock, pulse: Double, song: Double, audio: AudioFollower, scenes: [String]) {
        let t = CACurrentMediaTime() - start
        if measuring {
            gaps.append(gap); works.append(work)
            if let l = last {
                maxPulse = max(maxPulse, abs(pulse - l.1))
                if clock.beat < l.0, clock.beat - l.0 > -1000 { back += 1 }; if song < l.2 { songBack += 1 }
            }
            last = (clock.beat, pulse, song)
        }
        if t > nextTrace {
            nextTrace = t + 1; let m = audio.tempo
            var e = (CACurrentMediaTime() - audio.latency - m.anchor) / m.period - clock.beat; e -= e.rounded()
            trace += String(format: "  %4.1fs %6.1f bpm conf %.2f trust %.2f offset %+.2f beat\n", t, 60 / m.period, m.confidence, clock.trust, e)
        }
        if CommandLine.arguments.contains("--drag") { drag(t) }
        guard t > seconds else { return }
        func q(_ a: [Double]) -> String { let s = a.sorted(); return s.isEmpty ? "none" : [0.5, 0.99, 1].map { String(format: "%.2f", s[Int(Double(s.count - 1) * $0)] * 1000) }.joined(separator: " / ") }
        lock.lock()
        var s = "ms as p50 / p99 / max\ntick gap \(q(gaps))  main thread work \(q(works))\n"
        s += "frames sent to the GPU: " + gpuTimes.map { "\($0.key) \($0.value.count) (\(q($0.value)))" }.joined(separator: ", ") + "\n"
        for (k, times) in presented {
            let good = times.filter { $0 > 0 }.sorted(), d = zip(good.dropFirst(), good).map { $0 - $1 }
            s += "\(k): presented \(good.count) not shown \(times.count - good.count) gap \(q(d)) late (>12 ms) \(d.filter { $0 > 0.012 }.count)  gpu \(q(gpuTimes[k] ?? []))\n"
        }
        lock.unlock()
        s += "largest pulse step \(maxPulse) beat reversals \(back) song reversals \(songBack)\nhearing \(audio.hearing) latency \(audio.latency) problem \(audio.problem ?? "none")\nedge moves: " + scenes.joined(separator: ", ") + "\n" + trace
        try? s.write(toFile: path, atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }
}
