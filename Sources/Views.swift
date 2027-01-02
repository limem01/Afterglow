import SwiftUI

// MARK: Player window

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
