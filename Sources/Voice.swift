import AVFoundation
import Combine

enum Voice: String, CaseIterable {
    case heart = "af_heart"
    case michael = "am_michael"
    case bella = "af_bella"
    case jessica = "af_jessica"
    case nicole = "af_nicole"
    case sarah = "af_sarah"
    case adam = "am_adam"
    case echo = "am_echo"
    case liam = "am_liam"
    case onyx = "am_onyx"

    var label: String { String(rawValue.dropFirst(3)).capitalized }
}

struct VoiceError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// JSON requests over stdin, big-endian length plus readiness reply or WAV over stdout.
/// Only one request can be in flight. No text in arguments, temporary audio or logs.
final class Kokoro {
    private let worker = Process()
    private let input = Pipe()
    private let output = Pipe()
    var isRunning: Bool { worker.isRunning }

    /// The speech program sits next to this one, and the models are in the app's resources.
    /// Test programs in .build find both in that folder.
    init() throws {
        guard let program = Bundle.main.url(forAuxiliaryExecutable: "SpeechWorker"),
              let models = Bundle.main.url(forResource: "models", withExtension: nil) else {
            throw VoiceError(message: "Speech files are missing. Install the app again.")
        }
        worker.executableURL = program
        worker.arguments = [models.path]
        worker.standardInput = input
        worker.standardOutput = output
        worker.standardError = FileHandle.nullDevice
        try worker.run()
#if SAMPLE_UI_TEST
        SampleUI.event("worker", pid: worker.processIdentifier)
#endif
    }

    func stop() {
        if worker.isRunning { worker.terminate() }
    }

    deinit { stop() }

    func waitUntilReady() async throws {
        guard try await request(["op": "ready"]) == Data("ready".utf8) else {
            throw VoiceError(message: "Kokoro failed to initialize.")
        }
    }

    func render(_ text: String, voice: Voice) async throws -> Data {
        let wav = try await request(["voice": voice.rawValue, "text": text])
        guard wav.count > 44 else {
            throw VoiceError(message: "Kokoro could not render with \(voice.label). Check the voice file or choose another voice.")
        }
        return wav
    }

    private func request(_ payload: [String: String]) async throws -> Data {
        func read(_ count: Int) throws -> Data {
            var data = Data()
            while data.count < count {
                guard let block = try output.fileHandleForReading.read(upToCount: count - data.count),
                      !block.isEmpty else {
                    throw VoiceError(message: "Speech stopped unexpectedly. Enable Voice again, or reinstall the app if this repeats.")
                }
                data.append(block)
            }
            return data
        }
        var request = try JSONEncoder().encode(payload)
        request.append(10)
        try input.fileHandleForWriting.write(contentsOf: request)
        let count = try read(4).reduce(0) { ($0 << 8) + Int($1) }
        // An empty reply means that the worker could not serve this request. The callers report it.
        guard count <= 64_000_000 else { throw VoiceError(message: "Kokoro sent an invalid reply.") }
        return try read(count)
    }
}

@MainActor
final class Speech: ObservableObject {
    static let barCount = 9
    static let speeds: ClosedRange<Float> = 0.75...2
    @Published private(set) var levels: [CGFloat] = []
    /// True from the moment a reply is queued until the queue has been played.
    @Published private(set) var isSpeaking = false
    @Published private(set) var isPaused = false
    /// Changes the playback rate but not the pitch, also in the middle of a reply.
    var speed: Float = 1 { didSet { player?.rate = speed } }
    var onFailure: ((String) -> Void)?
    private var pending: [(String, Voice)] = []
    private var worker: Kokoro?
    private var player: AVAudioPlayer?
    private var task: Task<Void, Never>?

    func enqueue(_ text: String, voice: Voice) {
#if SAMPLE_UI_TEST
        SampleUI.event("queue")
#endif
        pending.append((text, voice))
        isSpeaking = true
        prepare()
    }

    /// Cut off the current playback, play this text, then continue with the queue.
    func replay(_ text: String, voice: Voice) {
        pending.insert((text, voice), at: 0)
        isSpeaking = true
        isPaused = false
        player?.stop()
        player = nil
        prepare()
    }

    /// Hold the current reply and the queue behind it. New replies still join the queue.
    func togglePause() {
        guard isSpeaking else { return }
        if isPaused {
            isPaused = false
            player?.play()
        } else if player?.isPlaying != false {
            isPaused = true
            player?.pause()
        }
    }

    // One task owns the pipe through startup and playback. Requests arriving
    // during startup join its queue without disabling the input controls.
    func prepare() {
        guard task == nil else { return }
        task = Task {
            do {
                try Task.checkCancellation()
                if worker?.isRunning != true {
                    let newWorker = try Kokoro()
                    worker = newWorker
                    try await newWorker.waitUntilReady()
                    try Task.checkCancellation()
#if SAMPLE_UI_TEST
                    SampleUI.event("ready")
#endif
                }
                while !pending.isEmpty, let worker {
                    let (line, selected) = pending.removeFirst()
#if SAMPLE_UI_TEST
                    SampleUI.event("render")
#endif
                    let wav = try await worker.render(line, voice: selected)
                    try Task.checkCancellation()
                    while isPaused { try await Task.sleep(for: .milliseconds(80)) }
                    let audio = try AVAudioPlayer(data: wav)
                    player = audio
                    audio.enableRate = true
                    audio.rate = speed
                    audio.isMeteringEnabled = true
#if SAMPLE_UI_TEST
                    audio.volume = 0
#endif
                    guard audio.play() else { throw VoiceError(message: "Check your audio output.") }
#if SAMPLE_UI_TEST
                    SampleUI.played(line, voice: selected, audio: audio)
#endif
                    // A replay replaces the player.
                    while player === audio, audio.isPlaying || isPaused {
                        if isPaused {
                            levels = []
                        } else {
                            audio.updateMeters()
                            // Map the last few output levels from -50…-12 dB to the bar heights.
                            let level = CGFloat((audio.averagePower(forChannel: 0) + 50) / 38)
                            levels = Array(levels.suffix(Self.barCount - 1)) + [min(1, max(0, level))]
                        }
                        try await Task.sleep(for: .milliseconds(80))
                    }
                    levels = []
                    player = nil
                }
                isSpeaking = false
                task = nil
            } catch {
                guard !Task.isCancelled else { return }
                stop()
                onFailure?(error.localizedDescription)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        pending.removeAll()
        isSpeaking = false
        isPaused = false
        player?.stop()
        player = nil
        levels = []
        worker?.stop()
        worker = nil
    }
}
