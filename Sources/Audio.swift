import CoreAudio
import Foundation
import os

struct Levels { var bass: Float = 0, loud: Float = 0, high: Float = 0 }

/// Follows the Mac's sound output through a Core Audio tap. Samples become a few numbers and are dropped.
final class AudioFollower {
    private struct State {
        var levels = Levels(), tempo = Tempo()
        var lowPass: Float = 0, lowPass2: Float = 0, bright: Float = 0
        var peaks = SIMD3<Float>(repeating: 0.02), lastSound = Date.distantPast
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let queue = DispatchQueue(label: "afterglow.audio", qos: .userInteractive)
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private var listening = false
    private var tracker: BeatTracker?        // used only on `queue`
    private var mono: [Float] = []
    /// Seconds between the tap hearing a sound and the speakers playing it. Large for Bluetooth.
    private(set) var latency = 0.0
    private(set) var running = false
    private(set) var problem: String?

    var levels: Levels { state.withLock { $0.levels } }
    var tempo: Tempo { state.withLock { $0.tempo } }
    /// Forget the old song's tempo.
    func newSong() { queue.async { [self] in tracker?.reset(); state.withLock { $0.tempo.confidence = 0 } } }
    /// False when macOS has not granted access: the tap then delivers silence.
    var hearing: Bool { state.withLock { Date().timeIntervalSince($0.lastSound) < 3 } }

    func start() {
        guard !running else { return }
        problem = nil
        do { try open(); running = true } catch { problem = "\(error)"; close() }
        if !listening {
            listening = true
            var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in
                guard let self, self.running else { return }
                self.stop(); self.start()
            }
        }
    }
    func stop() { close(); running = false; state.withLock { $0.levels = Levels(); $0.tempo.confidence = 0 } }

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
    private struct Failure: Error, CustomStringConvertible { let description: String }
    private func check(_ s: OSStatus, _ what: String) throws {
        if s != noErr { throw Failure(description: "\(what) failed (\(s))") }
    }

    private func open() throws {
        let d = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        d.name = "Afterglow"; d.isPrivate = true; d.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(d, &tap), "Listening to system audio")

        var format = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var a = Self.address(kAudioTapPropertyFormat)
        try check(AudioObjectGetPropertyData(tap, &a, 0, nil, &size, &format), "Reading the audio format")

        var output = AudioObjectID(0); size = 4
        a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &output), "Finding the speakers")
        var uid: Unmanaged<CFString>?; size = UInt32(MemoryLayout<CFString?>.size)
        a = Self.address(kAudioDevicePropertyDeviceUID)
        try check(AudioObjectGetPropertyData(output, &a, 0, nil, &size, &uid), "Reading the speakers")
        let outputUID = uid!.takeRetainedValue() as String

        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Afterglow", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: d.uuid.uuidString]],
        ]
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &device), "Opening the audio tap")
        let rate = Float(format.mSampleRate > 0 ? format.mSampleRate : 48000)
        func frames(_ s: AudioObjectPropertySelector) -> Double {
            var v: UInt32 = 0, n: UInt32 = 4
            var q = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            return AudioObjectGetPropertyData(output, &q, 0, nil, &n, &v) == noErr ? Double(v) : 0
        }
        latency = min(0.5, (frames(kAudioDevicePropertyLatency) + frames(kAudioDevicePropertySafetyOffset) + frames(kAudioDevicePropertyBufferFrameSize)) / Double(rate))
        queue.sync { tracker = BeatTracker(rate: Double(rate)) }
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { [weak self] _, input, when, _, _ in
            let host = when.pointee.mFlags.contains(.hostTimeValid) ? when.pointee.mHostTime : AudioGetCurrentHostTime()
            self?.analyse(input, rate, Double(AudioConvertHostTimeToNanos(host)) / 1e9)
        }, "Reading audio")
        try check(AudioDeviceStart(device, proc), "Starting audio")
    }

    private func close() {
        if device != kAudioObjectUnknown {
            if let proc { AudioDeviceStop(device, proc); AudioDeviceDestroyIOProcID(device, proc) }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        proc = nil; device = AudioObjectID(kAudioObjectUnknown); tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func analyse(_ list: UnsafePointer<AudioBufferList>, _ rate: Float, _ time: Double) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        // The tap comes after any input streams of the speakers' own device.
        guard let b = buffers.last, let data = b.mData, b.mNumberChannels > 0 else { return }
        let channels = Int(b.mNumberChannels), frames = Int(b.mDataByteSize) / 4 / channels
        guard frames > 0 else { return }
        let x = data.assumingMemoryBound(to: Float.self)
        if mono.count != frames { mono = [Float](repeating: 0, count: frames) }
        for i in 0..<frames { mono[i] = channels > 1 ? (x[i * channels] + x[i * channels + 1]) * 0.5 : x[i * channels] }
        mono.withUnsafeBufferPointer { tracker?.feed($0, time: time) }
        let tempo = tracker?.tempo ?? Tempo()
        state.withLock { s in
            s.tempo = tempo
            let kLow = 1 - exp(-2 * Float.pi * 130 / rate)
            let kHigh = 1 - exp(-2 * Float.pi * 5000 / rate)
            var sum = SIMD3<Float>.zero
            for v in mono {
                s.lowPass += kLow * (v - s.lowPass); s.lowPass2 += kLow * (s.lowPass - s.lowPass2)
                s.bright += kHigh * (v - s.bright); let h = v - s.bright
                sum += SIMD3(s.lowPass2 * s.lowPass2, v * v, h * h)
            }
            let rms = (sum / Float(frames)).squareRoot(), dt = Float(frames) / rate
            if rms.y > 0.0005 { s.lastSound = Date() }
            // Track recent loudness so quiet and loud songs move the lights equally.
            s.peaks = pointwiseMax(pointwiseMax(rms, s.peaks * exp(-dt / 8)), SIMD3(repeating: 0.002))
            let n = rms / s.peaks
            s.levels.bass += (n.x - s.levels.bass) * (1 - exp(-dt / (n.x > s.levels.bass ? 0.025 : 0.18)))
            s.levels.high += (n.z - s.levels.high) * (1 - exp(-dt / (n.z > s.levels.high ? 0.02 : 0.15)))
            s.levels.loud += (n.y - s.levels.loud) * (1 - exp(-dt / 0.3))
        }
    }
}
