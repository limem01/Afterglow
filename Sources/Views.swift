import SwiftUI
import Combine
import MetalKit

/// The per-frame values every view draws from.
final class Frame: ObservableObject {
    static let shared = Frame()
    var uniforms = Uniforms()
    var pulse = 0.0
    var colors = Palette.fallback, hue: Float = 0
    /// The same endless ring of cover colours the shaders use, softened towards white for reading.
    func tone(_ x: Double, white: Double) -> Color {
        let v = Double(hue) + x, y = (v - floor(v)) * 4, i = Int(y) & 3, f = Float(y - floor(y)), g = f * f * (3 - 2 * f)
        let c = colors[i] + (colors[(i + 1) & 3] - colors[i]) * g
        return Color(.sRGB, red: white + (1 - white) * Double(c.x), green: white + (1 - white) * Double(c.y), blue: white + (1 - white) * Double(c.z))
    }
    @Published var lyricTime = 0.0
    @Published var locked = false
    /// Where the player window is on the lyrics' screen, so the words can sit inside it.
    @Published var stage: CGRect?
    /// True while the player's buttons are on screen. The next line of lyrics then fades out to make room.
    var buttons = true, crowd = 1.0
}

final class Gpu {
    static let shared = Gpu()
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue, glow: MTLRenderPipelineState, cover: MTLRenderPipelineState, scene: MTLRenderPipelineState
    let blank: MTLTexture
    private init() {
        queue = device.makeCommandQueue()!
        let lib = try! device.makeLibrary(source: shaderSource, options: nil)
        func pipe(_ f: String, _ format: MTLPixelFormat = .bgra8Unorm) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "vmain"); d.fragmentFunction = lib.makeFunction(name: f)
            d.colorAttachments[0].pixelFormat = format
            return try! lib.device.makeRenderPipelineState(descriptor: d)
        }
        glow = pipe("glowMain"); cover = pipe("stageMain"); scene = pipe("sceneMain", .rgba16Float)
        blank = device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false))!
    }
    func texture(_ image: CGImage) -> MTLTexture? {
        // Black-and-white files have a single channel, which would show as red. Redraw every cover in plain sRGB first.
        guard let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let plain = c.makeImage() else { return nil }
        return try? MTKTextureLoader(device: device).newTexture(cgImage: plain, options: [.generateMipmaps: true, .allocateMipmaps: true, .SRGB: false,
            .textureUsage: MTLTextureUsage([.shaderRead, .renderTarget]).rawValue])
    }
}

/// Drawn by hand on each tick, because display-driven views may stop while the screen is locked.
/// Uses the Metal layer directly: MTKView only moves on to a new frame inside its own draw cycle.
final class EffectView: NSView {
    enum Kind { case glow, cover }
    let kind: Kind
    private let metal = CAMetalLayer()
    private var texture: MTLTexture?, old: MTLTexture?, shown: CGImage?, fade: Float = 1
    private var world: MTLTexture?, card: Float = 0
    init(_ kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        metal.device = Gpu.shared.device; metal.pixelFormat = .bgra8Unorm; metal.framebufferOnly = true
        metal.isOpaque = kind == .cover; metal.maximumDrawableCount = 3
        layer = metal; wantsLayer = true
        // Match the cover's colour space, or a wide-colour display oversaturates everything.
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    }
    required init(coder: NSCoder) { fatalError() }

    func render(_ dt: Float) {
        guard bounds.width > 1, let window else { return }
        // The glow is soft, so one pixel per point is enough and four times cheaper.
        let scale = kind == .glow ? 1 : window.backingScaleFactor
        let want = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if metal.drawableSize != want { metal.contentsScale = scale; metal.drawableSize = want }
        var u = Frame.shared.uniforms
        u.size = [Float(bounds.width), Float(bounds.height)]
        if kind == .glow, let s = window.screen, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {
            u.notch = [Float(r.minX - l.maxX), Float(s.safeAreaInsets.top)]
        }
        if kind == .cover {
            let art = Player.shared.artwork
            if art !== shown {
                shown = art
                // Loaded in the background so a new song does not cost a frame.
                if let art { DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    let t = Gpu.shared.texture(art)
                    DispatchQueue.main.async { guard let self, self.shown === art else { return }; self.old = self.texture ?? t; self.texture = t; self.fade = 0 }
                } } else { texture = nil; old = nil }
            }
            fade = min(1, fade + dt / 1.2)
            u.artMix = fade * fade * (3 - 2 * fade)
            card += ((texture != nil && Settings.shared.showCover ? 1 : 0) - card) * (1 - exp(-dt / 0.4))
            u.card = card
            let w = Int(want.width / 4), h = Int(want.height / 4)
            if world?.width != w || world?.height != h {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: max(w, 1), height: max(h, 1), mipmapped: false)
                d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
                world = Gpu.shared.device.makeTexture(descriptor: d)
            }
        }
        guard let drawable = metal.nextDrawable() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: kind == .cover ? 1 : 0)
        guard let b = Gpu.shared.queue.makeCommandBuffer() else { return }
        if kind == .cover {
            let first = MTLRenderPassDescriptor()
            first.colorAttachments[0].texture = world; first.colorAttachments[0].loadAction = .dontCare; first.colorAttachments[0].storeAction = .store
            guard let e = b.makeRenderCommandEncoder(descriptor: first) else { return }
            e.setRenderPipelineState(Gpu.shared.scene)
            e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
            e.setFragmentTexture(texture ?? Gpu.shared.blank, index: 0); e.setFragmentTexture(old ?? texture ?? Gpu.shared.blank, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        }
        guard let e = b.makeRenderCommandEncoder(descriptor: pass) else { return }
        do {
            e.setRenderPipelineState(kind == .glow ? Gpu.shared.glow : Gpu.shared.cover)
            e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
            if kind == .cover { e.setFragmentTexture(texture ?? Gpu.shared.blank, index: 0); e.setFragmentTexture(old ?? texture ?? Gpu.shared.blank, index: 1); e.setFragmentTexture(world, index: 2) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        e.endEncoding()
        if let probe = Probe.shared {
            let k = kind
            drawable.addPresentedHandler { probe.shown(k, $0.presentedTime) }
            b.addCompletedHandler { probe.gpu(k, $0.gpuEndTime - $0.gpuStartTime) }
        }
        b.present(drawable); b.commit()
    }
}

struct CoverView: NSViewRepresentable {
    let view: EffectView
    func makeNSView(context: Context) -> EffectView { view }
    func updateNSView(_ v: EffectView, context: Context) {}
}

// MARK: Lyrics

private let wordIcons: [String: String] = [
    "city": "building.2.fill", "town": "building.2.fill", "towns": "building.2.fill", "home": "house.fill", "house": "house.fill",
    "love": "heart.fill", "heart": "heart.fill", "fire": "flame.fill", "burn": "flame.fill", "star": "star.fill", "stars": "star.fill",
    "moon": "moon.fill", "night": "moon.stars.fill", "sun": "sun.max.fill", "rain": "cloud.rain.fill", "snow": "snowflake", "cold": "snowflake",
    "car": "car.fill", "drive": "car.fill", "phone": "phone.fill", "call": "phone.fill", "money": "dollarsign.circle.fill", "crown": "crown.fill",
    "eyes": "eyes", "music": "music.note", "song": "music.note", "world": "globe.americas.fill", "fly": "airplane", "plane": "airplane",
    "time": "clock.fill", "light": "lightbulb.fill", "lights": "lightbulb.fill", "lightning": "bolt.fill", "king": "crown.fill", "water": "drop.fill", "tears": "drop.fill",
]

/// Words that carry a colour of their own lend it to the lights for a moment.
let wordColors: [String: SIMD4<Float>] = {
    let red: SIMD4<Float> = [1, 0.12, 0.10, 1], fire: SIMD4<Float> = [1, 0.42, 0.08, 1], gold: SIMD4<Float> = [1, 0.75, 0.25, 1], blue: SIMD4<Float> = [0.10, 0.40, 1, 1]
    let sea: SIMD4<Float> = [0.05, 0.75, 0.9, 1], green: SIMD4<Float> = [0.15, 0.9, 0.4, 1], pink: SIMD4<Float> = [1, 0.30, 0.60, 1], violet: SIMD4<Float> = [0.55, 0.25, 1, 1], ice: SIMD4<Float> = [0.65, 0.88, 1, 1]
    var d: [String: SIMD4<Float>] = [:]
    for (c, w) in [(red, "red blood danger"), (fire, "fire flame flames burn burning"), (gold, "gold golden sun sunshine sunlight sunrise"), (blue, "blue rain sky tears"), (sea, "ocean sea water waves"),
                   (green, "green money jungle"), (pink, "love heart lips kiss rose roses"), (violet, "purple night midnight dream dreams"), (ice, "ice cold snow winter diamond diamonds moon moonlight stars")] {
        for k in w.split(separator: " ") { d[String(k)] = c }
    }
    return d
}()

struct LyricsView: View {
    @ObservedObject var frame = Frame.shared
    @ObservedObject var player = Player.shared
    @ObservedObject var settings = Settings.shared

    var body: some View {
        let t = frame.lyricTime, all = player.lyrics.phrases
        GeometryReader { g in
            ZStack {
                if frame.locked, frame.stage == nil { Color.black.opacity(0.35) }
                if frame.locked, frame.stage != nil, settings.lockClock {
                    TimelineView(.everyMinute) { Text($0.date, format: .dateTime.hour().minute()).font(.system(size: 30, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.55)) }
                        .position(x: g.size.width / 2, y: g.size.height * 0.075)
                }
                ZStack { if settings.lyricsOn { ForEach(visible(all, t), id: \.self) { phrase(all, $0, t) } } }
                    .scaleEffect(frame.stage.map { min(1, $0.width / g.size.width + 0.02) } ?? 1)
                    .frame(width: g.size.width * 0.9)
                    .position(frame.stage.map { CGPoint(x: $0.midX, y: $0.minY + $0.height * ($0.height > 850 ? 0.735 : 0.645)) } ?? CGPoint(x: g.size.width / 2, y: g.size.height * (frame.locked ? 0.47 : 0.8)))
            }
        }
        .ignoresSafeArea()
    }

    private static let lead = 0.30, glide = 0.75
    /// How far the lyrics have scrolled. It glides from line to line, so the words above and below travel together.
    private func scroll(_ all: [Phrase], _ t: Double) -> (Double, Int) {
        guard let i = all.lastIndex(where: { $0.start - Self.lead <= t }) else { return (-1, -1) }
        let span = i > 0 ? min(Self.glide, max(0.25, all[i].start - all[i - 1].start)) : Self.glide
        return (Double(i) - 1 + ease((t - all[i].start + Self.lead) / span), i)
    }
    private func visible(_ all: [Phrase], _ t: Double) -> [Int] {
        let i = scroll(all, t).1
        return Array(max(0, i - 1)..<min(all.count, i + 3))
    }
    private func ease(_ x: Double) -> Double { let c = min(max(x, 0), 1); return c * c * c * (c * (c * 6 - 15) + 10) }

    private func phrase(_ all: [Phrase], _ n: Int, _ t: Double) -> some View {
        let p = all[n], size = settings.lyricSize, away = Double(n) - scroll(all, t).0       // 0 is centre, 1 is the line to come
        // Lines rest in the dark during long pauses and return just before the singing does.
        let nextStart = n + 1 < all.count ? all[n + 1].start : .infinity
        let rest = away < 0.5 ? 1 - ease((t - p.end - 1.2) / 1.2) * (nextStart - p.end > 3 ? 1 : 0) : ease((t - p.start + 2.6) / 1.0)
        let near = max(0, 1 - abs(away)), shown = (away >= 0 ? 0.45 + 0.55 * near : max(0, 1 + away * 1.15)) * rest * (away > 1.02 ? max(0, 1 - (away - 1) * 3) : 1)
        let room = frame.locked || frame.stage == nil ? 1 : 1 - frame.crowd * ease((away - 0.2) / 0.6)
        let rtl = p.words.contains { $0.text.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) } }
        return HStack(alignment: .firstTextBaseline, spacing: size * 0.25) {
            ForEach(p.words.indices, id: \.self) { k in
                let w = p.words[k], next = k + 1 < p.words.count ? p.words[k + 1].start : max(p.end, w.start + 0.25)
                // Light sweeps through the letters without stopping between words, and each word rises gently as it passes.
                let long = min(max(next - w.start, 0.12), 1.4), x = (t - w.start + 0.06) / long, sweep = min(max(x, 0), 1) * 1.5 - 0.25
                let wave = ease((t - w.start + 0.25) / 0.45) * (1 - ease((t - next) / 0.9))
                let lit = settings.lyricAlbum ? frame.tone(Double(k) * 0.045, white: 0.42) : .white, dim = Color.white.opacity(0.30)
                let paint = LinearGradient(stops: [.init(color: lit, location: min(max(sweep - 0.25, 0), 1)), .init(color: x <= 0 ? dim : x >= 1 ? lit : dim, location: min(max(sweep + 0.25, 0), 1))], startPoint: rtl ? .trailing : .leading, endPoint: rtl ? .leading : .trailing)
                HStack(spacing: size * 0.12) {
                    Text(w.text)
                    if settings.icons, let icon = wordIcons[w.text.lowercased().trimmingCharacters(in: .punctuationCharacters)] { Image(systemName: icon).font(.system(size: size * 0.78, weight: .semibold)) }
                }
                .foregroundStyle(paint)
                .shadow(color: frame.tone(Double(k) * 0.045, white: 0.1).opacity(0.75 * wave), radius: size * 0.28)
                .offset(y: -wave * size * 0.07)
            }
        }
        .font(.system(size: size, weight: .semibold, design: settings.design))
        .lineLimit(1).fixedSize()
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .scaleEffect(0.72 + 0.28 * near)
        .blur(radius: (1 - near) * 2.5)
        .offset(y: away * size * 1.25)
        .opacity(shown * room * (settings.nextLine ? 1 : 1 - ease((away - 0.2) / 0.6)))
    }
}

// MARK: Player window

/// A thin line showing where the song is. Click or drag it to move through the song.
struct SeekLine: View {
    @ObservedObject var player = Player.shared
    @Binding var dragging: Bool
    let touched: () -> Void
    @State private var target = 0.0
    @State private var hover = false
    /// Where the line is in the window, for the automatic test.
    static var place = CGRect.zero

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let length = max(player.track.duration, 1), at = dragging ? target : min(max(player.position / length, 0), 1), thick = hover || dragging
            HStack(spacing: 10) {
                label(at * length)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18)).frame(height: thick ? 4 : 2)
                        Capsule().fill(Frame.shared.tone(0, white: 0.45)).frame(width: max(2, g.size.width * at), height: thick ? 4 : 2)
                        Circle().fill(.white).frame(width: 10, height: 10).offset(x: g.size.width * at - 5).opacity(thick ? 1 : 0)
                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                    .onHover { hover = $0 }
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { target = min(max($0.location.x / g.size.width, 0), 1); dragging = true; touched() }
                        .onEnded { player.seek(to: min(max($0.location.x / g.size.width, 0), 1) * length); dragging = false; touched() })
                    .onAppear { Self.place = g.frame(in: .global) }
                    .onChange(of: g.frame(in: .global)) { Self.place = $1 }
                }.frame(height: 18)
                label(length)
            }
            .animation(.easeOut(duration: 0.15), value: thick)
        }
        .frame(maxWidth: 620)
        .accessibilityElement().accessibilityLabel("Song position")
        .accessibilityAdjustableAction { player.skip($0 == .increment ? 15 : -15) }
    }
    private func label(_ s: Double) -> some View {
        Text(String(format: "%d:%02d", Int(s) / 60, Int(s) % 60)).font(.caption2.monospacedDigit()).opacity(0.6).frame(width: 36)
    }
}

struct StageView: View {
    let cover: EffectView
    @ObservedObject var player = Player.shared
    @ObservedObject var settings = Settings.shared
    @ObservedObject var status = Status.shared
    @State private var showControls = true
    @State private var lastMove = Date()
    @State private var dragging = false
    private let clock = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color.black
            CoverView(view: cover)
            if player.track.title.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "sparkles").font(.system(size: 44))
                    Text("Play something in Spotify or Music").font(.title2.bold())
                    Button("Try the demo") { player.setDemo(true) }.buttonStyle(.bordered)
                }.foregroundStyle(.white)
            }
            VStack(spacing: 11) {
                Spacer()
                if status.deaf {
                    Button("Afterglow cannot hear the music, so the beat is not synced. Allow it in System Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    }.buttonStyle(.borderedProminent)
                }
                if let p = player.problem { Text(p).font(.callout).padding(10).background(.black.opacity(0.7), in: .rect(cornerRadius: 10)) }
                if !player.track.title.isEmpty, showControls {
                    VStack(spacing: 3) {
                        Text(player.track.title).font(.title3.bold()).lineLimit(1)
                        Text(player.track.artist).font(.callout).opacity(0.75).lineLimit(1)
                    }.frame(maxWidth: 420).shadow(radius: 6)
                }
                if showControls {
                    HStack(spacing: 14) {
                        round("gobackward.15", "Back 15 seconds") { player.skip(-15) }
                        round("backward.fill", "Previous song", player.previous)
                        round(player.playing ? "pause.fill" : "play.fill", "Play or pause", big: true, player.toggle)
                        round("forward.fill", "Next song", player.next)
                        round("goforward.15", "Forward 15 seconds") { player.skip(15) }
                    }
                    HStack(spacing: 10) {
                        round("lightbulb.fill", "Edge glow", on: settings.glowOn) { settings.glowOn.toggle() }
                        round("quote.bubble.fill", "Lyrics", on: settings.lyricsOn) { settings.lyricsOn.toggle() }
                        round("lock.fill", "Show on the lock screen", on: settings.lockScreen) { settings.lockScreen.toggle() }
                        round("slider.horizontal.3", "Settings") { AppMain.shared?.openSettings() }
                    }
                    if !player.track.title.isEmpty { SeekLine(dragging: $dragging) { lastMove = Date() }.padding(.horizontal, 40) }
                }
            }
            .foregroundStyle(.white).padding(.bottom, 24)
            // Part of the window rather than a sheet, because an open sheet stops the app from quitting.
            if Probe.shared == nil, !settings.welcomed || settings.showWelcome { Color.black.opacity(0.55); WelcomeView() }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onChange(of: showControls, initial: true) { Frame.shared.buttons = showControls }
        .onContinuousHover { if case .active = $0 { lastMove = Date(); if !showControls { withAnimation { showControls = true } } } }
        .onReceive(clock) { _ in if showControls, !dragging, !player.track.title.isEmpty, Date().timeIntervalSince(lastMove) > 3 { withAnimation(.easeOut(duration: 0.6)) { showControls = false }; NSCursor.setHiddenUntilMouseMoves(true) } }
    }

    private func round(_ icon: String, _ help: String, big: Bool = false, on: Bool = true, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: big ? 20 : 14, weight: .semibold))
                .frame(width: big ? 52 : 38, height: big ? 52 : 38)
                .background(.ultraThinMaterial, in: .circle).opacity(on ? 1 : 0.45)
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}
