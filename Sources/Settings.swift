import SwiftUI
#if os(macOS)
import ServiceManagement
#endif

final class Settings: ObservableObject {
    static let shared = Settings()
    // Tests use their own settings, so they never change the user's.
    private static let store = CommandLine.arguments.contains("--test-settings") ? UserDefaults(suiteName: "local.afterglow.test")! : .standard
    private static func get<T>(_ k: String, _ d: T) -> T { store.object(forKey: k) as? T ?? d }
    private func put(_ k: String, _ v: Any) { Self.store.set(v, forKey: k) }

    @Published var glowOn = get("glowOn", true) { didSet { put("glowOn", glowOn) } }
    @Published var beatSync = get("beatSync", true) { didSet { put("beatSync", beatSync) } }
    @Published var thickness = get("thickness", 20.0) { didSet { put("thickness", thickness) } }
    @Published var glow = get("glow", 0.7) { didSet { put("glow", glow) } }
    @Published var wrapNotch = get("wrapNotch", false) { didSet { put("wrapNotch", wrapNotch) } }
    @Published var albumColors = get("albumColors", true) { didSet { put("albumColors", albumColors) } }
    @Published var custom1 = load("custom1", [1, 0.25, 0.75]) { didSet { save("custom1", custom1) } }
    @Published var custom2 = load("custom2", [0.55, 0.2, 1]) { didSet { save("custom2", custom2) } }
    @Published var light = get("light", 1.0) { didSet { put("light", light) } }
    @Published var showCover = get("showCover", true) { didSet { put("showCover", showCover) } }
    @Published var edgeBright = get("edgeBright", 1.0) { didSet { put("edgeBright", edgeBright) } }
    /// Off: once the Mac is unlocked nothing is drawn over the desktop, only inside Afterglow's own window.
    @Published var onDesktop = get("onDesktop", false) { didSet { put("onDesktop", onDesktop) } }
    @Published var lockScreen = get("lockScreen", true) { didSet { put("lockScreen", lockScreen) } }
    @Published var icons = get("icons", false) { didSet { put("icons", icons) } }
    @Published var lyricSize = get("lyricSize", 60.0) { didSet { put("lyricSize", lyricSize) } }
    @Published var nudge = get("nudge", 0.0) { didSet { put("nudge", nudge) } }
    @Published var keepAwake = get("keepAwake", false) { didSet { put("keepAwake", keepAwake) } }

    @Published var style = get("background", 0) { didSet { put("background", style) } }
    @Published var vivid = get("vivid", 1.0) { didSet { put("vivid", vivid) } }
    @Published var spread = get("spread", 1.0) { didSet { put("spread", spread) } }
    @Published var beat = get("beat", 1.0) { didSet { put("beat", beat) } }
    @Published var pace = get("pace", 1.0) { didSet { put("pace", pace) } }
    /// -1 lets the edge change its move by itself.
    @Published var edgeMove = get("edgeMove", -1) { didSet { put("edgeMove", edgeMove) } }
    @Published var coverSize = get("coverSize", 1.0) { didSet { put("coverSize", coverSize) } }
    @Published var corner = get("corner", 0.09) { didSet { put("corner", corner) } }
    @Published var bounce = get("bounce", 1.0) { didSet { put("bounce", bounce) } }
    @Published var lyricsOn = get("lyricsOn", true) { didSet { put("lyricsOn", lyricsOn) } }
    @Published var nextLine = get("nextLine", true) { didSet { put("nextLine", nextLine) } }
    @Published var lyricFont = get("lyricFont", 0) { didSet { put("lyricFont", lyricFont) } }
    @Published var lyricAlbum = get("lyricAlbum", true) { didSet { put("lyricAlbum", lyricAlbum) } }
    /// On the lock screen: 0 the whole show, 1 only the edge light and lyrics over the wallpaper.
    @Published var lockStyle = get("lockStyle", 0) { didSet { put("lockStyle", lockStyle) } }
    @Published var lockAwake = get("lockAwake", true) { didSet { put("lockAwake", lockAwake) } }
    @Published var keysDark = get("keysDark", true) { didSet { put("keysDark", keysDark) } }
    @Published var lockClock = get("lockClock", true) { didSet { put("lockClock", lockClock) } }
    @Published var welcomed = get("welcomed", false) { didSet { put("welcomed", welcomed) } }
    @Published var showWelcome = false
    /// Mac: tell an iPad on the same Wi-Fi what is playing. iPad: where the music comes from (PadSource).
    @Published var beam = get("beam", false) { didSet { put("beam", beam) } }
    @Published var source = get("source", 0) { didSet { put("source", source) } }

    var design: Font.Design { [.rounded, .default, .serif, .monospaced][min(max(lyricFont, 0), 3)] }

    func apply(_ l: Look) {
        style = l.style; light = l.light; vivid = l.vivid; spread = l.spread; beat = l.beat; pace = l.pace
        edgeBright = l.edge; thickness = l.thickness; glow = l.glow; edgeMove = l.move; coverSize = l.cover; bounce = l.bounce
    }
    func matches(_ l: Look) -> Bool {
        style == l.style && light == l.light && vivid == l.vivid && spread == l.spread && beat == l.beat && pace == l.pace && edgeBright == l.edge
            && thickness == l.thickness && glow == l.glow && edgeMove == l.move && coverSize == l.cover && bounce == l.bounce
    }
    func reset() {
        apply(Look.all[0]); corner = 0.09; showCover = true; glowOn = true; beatSync = true; wrapNotch = false; albumColors = true
        lyricsOn = true; onDesktop = false; nextLine = true; lyricFont = 0; lyricAlbum = true; lyricSize = 60; icons = false; nudge = 0
        lockScreen = true; lockStyle = 0; lockAwake = true; lockClock = true; keysDark = true; keepAwake = false
    }

    private static func load(_ k: String, _ d: [Double]) -> Color {
        let v = store.object(forKey: k) as? [Double] ?? d
        return Color(.sRGB, red: v[0], green: v[1], blue: v[2])
    }
    private func save(_ k: String, _ c: Color) {
        let v = c.vector
        put(k, [Double(v.x), Double(v.y), Double(v.z)])
    }
}

extension Color {
    var vector: SIMD4<Float> {
        #if os(macOS)
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return [1, 1, 1, 1] }
        return [Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1]
        #else
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [Float(r), Float(g), Float(b), 1]
        #endif
    }
}

/// A ready-made combination of the visual settings.
struct Look: Identifiable {
    let name: String, icon: String
    let style: Int, light, vivid, spread, beat, pace, edge, thickness, glow: Double, move: Int, cover, bounce: Double
    var id: String { name }
    static let all = [
        Look(name: "Afterglow", icon: "sparkles", style: 0, light: 1, vivid: 1, spread: 1, beat: 1, pace: 1, edge: 1, thickness: 20, glow: 0.7, move: -1, cover: 1, bounce: 1),
        Look(name: "Calm", icon: "leaf", style: 0, light: 0.8, vivid: 0.9, spread: 1.25, beat: 0.55, pace: 0.55, edge: 0.75, thickness: 16, glow: 0.9, move: 3, cover: 1, bounce: 0.4),
        Look(name: "Party", icon: "flame", style: 2, light: 1.4, vivid: 1.3, spread: 1.1, beat: 1.4, pace: 1.6, edge: 1, thickness: 28, glow: 0.8, move: -1, cover: 1, bounce: 2.2),
        Look(name: "Aurora", icon: "wind", style: 1, light: 1.1, vivid: 1.1, spread: 1.1, beat: 0.9, pace: 0.9, edge: 0.85, thickness: 18, glow: 0.8, move: 1, cover: 0.9, bounce: 0.7),
        Look(name: "Cinema", icon: "film", style: 3, light: 1, vivid: 1, spread: 1.3, beat: 0.8, pace: 0.7, edge: 0.6, thickness: 14, glow: 0.8, move: 3, cover: 1.1, bounce: 0.6),
        Look(name: "Night", icon: "moon", style: 0, light: 0.5, vivid: 0.9, spread: 0.85, beat: 0.7, pace: 0.7, edge: 0.5, thickness: 12, glow: 0.6, move: 1, cover: 0.9, bounce: 0.5),
    ]
}

#if os(macOS)
/// Opening Afterglow when the user logs in.
enum Login {
    static var on: Bool { SMAppService.mainApp.status == .enabled }
    /// Returns what the user should know if it did not work.
    static func set(_ on: Bool) -> String? {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { return "macOS did not allow this. Move Afterglow to the Applications folder and try again." }
        return on && !Self.on ? "Allow Afterglow in System Settings > General > Login Items." : nil
    }
}

/// A short diary in ~/Library/Logs/Afterglow.log, to find out what happened while the screen was locked. No song names.
enum Diary {
    private static let file = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/Afterglow.log")
    static func note(_ s: String) {
        let line = Data("\(Date().formatted(.iso8601)) \(s)\n".utf8)
        if let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int, size < 200_000, let h = try? FileHandle(forWritingTo: file) {
            defer { try? h.close() }
            _ = try? h.seekToEnd(); try? h.write(contentsOf: line)
        } else { try? line.write(to: file) }
    }
}
#endif
