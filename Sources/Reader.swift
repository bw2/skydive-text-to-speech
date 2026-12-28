import SwiftUI

@MainActor
final class Reader: ObservableObject {
    // Both settings are saved in the app's preferences.
    @Published var voice: Voice { didSet { UserDefaults.standard.set(voice.rawValue, forKey: "voice") } }
    @Published var speed: Float {
        didSet {
            speech.speed = speed
            UserDefaults.standard.set(speed, forKey: "speed")
        }
    }
    @Published private(set) var enabled = false
    @Published private(set) var needsAccess = true
    @Published private(set) var error: String?
    @Published private(set) var lastReply: String?
    private var polling: Task<Void, Never>?
    let speech = Speech()

    /// Reading starts again after a restart, so a restart would undo a manual stop.
    var canRestartUnnoticed: Bool { (enabled || needsAccess || error != nil) && !speech.isSpeaking }

    init() {
        voice = UserDefaults.standard.string(forKey: "voice").flatMap(Voice.init) ?? .heart
        let savedSpeed = UserDefaults.standard.float(forKey: "speed")
        speed = Speech.speeds.contains(savedSpeed) ? savedSpeed : 1
        speech.speed = speed
        speech.onFailure = { [weak self] reason in self?.stop(error: reason) }
    }

    /// Works after a manual stop too. Uses the voice that is selected now.
    func replayLastReply() {
        if let lastReply { speech.replay(lastReply, voice: voice) }
    }

    // Treat the first authorized check as a grant. Unchanged access must
    // respect a manual stop or an error, even when the app becomes active.
    func refreshAccess() {
        let missing = !Input.hasScreenAccess()
        guard needsAccess != missing else { return }
        needsAccess = missing
        if missing { stop() } else { start() }
    }

    func stop(error reason: String? = nil) {
        polling?.cancel()
        polling = nil
        speech.stop()
        enabled = false
        error = reason
    }

    func toggle() {
        if enabled { stop(); return }
        refreshAccess()
        if needsAccess {
            Input.requestScreenAccess()
        } else if !enabled {
            start()
        }
    }

    private func start() {
        error = nil
        enabled = true
        speech.prepare()
        polling = Task {
            var transcript = Transcript()
            var preferredWindow: CGWindowID?
            var failures = 0
            do {
                while !Task.isCancelled {
                    let result: Reading?
                    do {
                        result = try await Input.ocr(preferred: &preferredWindow)
                        failures = 0
                    } catch {
                        try Task.checkCancellation()
                        refreshAccess()
                        guard !needsAccess else { return }
                        // Windows can disappear during capture. Treat a transient
                        // failure as a missing frame and surface persistent errors.
                        if !Input.screenIsLockedOrAsleep() { failures += 1 }
                        guard failures < 3 else { throw error }
                        result = nil
                    }
                    try Task.checkCancellation()
#if SAMPLE_UI_TEST
                    SampleUI.observed(result)
#endif
                    if let line = transcript.observe(result?.text, at: ProcessInfo.processInfo.systemUptime,
                                                     capsule: result?.isCapsule == true) {
                        lastReply = transcript.lastReply
                        speech.enqueue(line, voice: voice)
                    }
                    // Three matching OCR observations must span at least 0.9 s.
                    try await Task.sleep(for: .milliseconds(result?.text == nil ? 400 : 450))
                }
            } catch {
                guard !Task.isCancelled else { return }
                stop(error: "Reading stopped. \(error.localizedDescription) Click the speaker to retry.")
            }
        }
    }
}
