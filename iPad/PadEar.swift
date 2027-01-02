import AVFoundation
import QuartzCore
import ShazamKit

/// Listens through the microphone for the beat and, if asked, for which song it is. Nothing is recorded.
final class PadEar: NSObject, SHSessionDelegate {
    private let ear = Ear(), queue = DispatchQueue(label: "afterglow.ear", qos: .userInteractive)
    private var engine: AVAudioEngine?, shazam: SHSession?, mono: [Float] = [], resumeAt = 0.0     // the last three only on `queue`
    private var recognise = false, starting = false
    private(set) var problem: String?
    var onSong: ((_ title: String, _ artist: String, _ art: URL?, _ position: Double) -> Void)?
    var levels: Levels { ear.levels }
    var tempo: Tempo { ear.tempo }
    var quiet: Double { ear.quiet }
    var running: Bool { engine != nil }
    func newSong() { queue.async { [ear] in ear.newSong() } }

    func start(recognise r: Bool) {
        guard engine == nil, !starting else { return }
        starting = true
        AVAudioApplication.requestRecordPermission { ok in DispatchQueue.main.async { [self] in
            starting = false
            guard ok else { problem = "Allow the microphone in Settings > Apps > Afterglow, so the lights can follow the music."; return }
            do { try open(r); problem = nil } catch { stop(); problem = "The microphone could not start." }
        } }
    }
    private func open(_ r: Bool) throws {
        let s = AVAudioSession.sharedInstance()
        // Mixing leaves the music playing in the other app.
        try s.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP]); try s.setActive(true)
        let e = AVAudioEngine(), f = e.inputNode.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
        queue.sync {
            ear.open(rate: f.sampleRate); recognise = r; resumeAt = 0; shazam = nil
            if r { shazam = SHSession(); shazam?.delegate = self }
        }
        e.inputNode.installTap(onBus: 0, bufferSize: 1024, format: f) { [weak self] b, when in self?.queue.async { self?.hear(b, when) } }
        try e.start(); engine = e
    }
    func stop() {
        guard let e = engine else { return }
        e.inputNode.removeTap(onBus: 0); e.stop(); engine = nil; ear.rest()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    private func hear(_ b: AVAudioPCMBuffer, _ when: AVAudioTime) {
        guard let x = b.floatChannelData?[0] else { return }
        let start = AVAudioTime.seconds(forHostTime: when.hostTime)
        ear.feed(UnsafeBufferPointer(start: x, count: Int(b.frameLength)), time: start)
        if recognise, CACurrentMediaTime() > resumeAt, ear.quiet < 1 { shazam?.matchStreamingBuffer(b, at: when) }
    }
    // Once a song is found, rest a while, then look again in case it changed or was moved.
    func session(_ s: SHSession, didFind m: SHMatch) {
        guard let i = m.mediaItems.first, let title = i.title else { return }
        let position = i.predictedCurrentMatchOffset, artist = i.artist ?? "", art = i.artworkURL
        queue.async { [self] in guard s === shazam, CACurrentMediaTime() > resumeAt else { return }; resumeAt = CACurrentMediaTime() + 12
            shazam = SHSession(); shazam?.delegate = self
            DispatchQueue.main.async { [self] in problem = nil; onSong?(title, artist, art, position) } }
    }
    func session(_ s: SHSession, didNotFindMatchFor signature: SHSignature, error: Error?) {
        guard let error = error as? SHError else { return }
        let missing = error.code == .matchAttemptFailed
        queue.async { [self] in resumeAt = CACurrentMediaTime() + (missing ? 20 : 4) }
        DispatchQueue.main.async { [self] in problem = missing ? "The song could not be recognised right now. The lights still follow the beat." : nil }
    }
}
