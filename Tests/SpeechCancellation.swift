import AVFoundation

/// Receives the test events that Voice.swift sends in SAMPLE_UI_TEST builds.
@MainActor
enum SampleUI {
    static var startedWorkers = 0
    static var readyWorkers = 0
    static var startedRenders = 0

    nonisolated static func event(_ name: String, pid: Int32 = 0) {
        MainActor.assumeIsolated {
            if name == "worker" { startedWorkers += 1 }
            if name == "ready" { readyWorkers += 1 }
            if name == "render" { startedRenders += 1 }
        }
    }

    static func played(_ line: String, voice: Voice, audio: AVAudioPlayer) {
        SpeechCancellation.fail("cancelled speech was played: \(line)")
    }
}

/// Stop the real speech queue before and during rendering. Nothing may reach playback.
/// No window or screen access. SAMPLE_UI_TEST builds mute the player if this test fails.
/// The executable must be in .build, because Speech finds the worker and the models beside it.
@main
@MainActor
enum SpeechCancellation {
    nonisolated static func fail(_ reason: String) -> Never {
        print("FAIL", reason)
        exit(1)
    }

    static func wait(until condition: () -> Bool, orFail reason: String) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while !condition() {
            guard ProcessInfo.processInfo.systemUptime < deadline else { fail(reason) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    static func main() async throws {
        signal(SIGPIPE, SIG_IGN)
        let speech = Speech()
        speech.onFailure = { fail("stopping was reported as an error: \($0)") }

        speech.enqueue("This reply is cancelled while the model loads.", voice: .heart)
        try await Task.sleep(for: .milliseconds(200))
        guard SampleUI.startedWorkers == 1 else { fail("the first reply did not start one worker") }
        guard SampleUI.readyWorkers == 0 else { fail("the model loaded before the first stop") }
        speech.stop()
        // A reply left in the queue would play once the next worker is ready.
        speech.prepare()
        try await wait(until: { SampleUI.readyWorkers == 1 }, orFail: "the worker did not start")
        try await Task.sleep(for: .milliseconds(2000))
        guard SampleUI.startedWorkers == 2 else { fail("the restart did not start exactly one worker") }
        print("PASS reply queued during startup is dropped, also after a restart")

        speech.enqueue("This reply is cancelled while the speech is generated.", voice: .heart)
        speech.enqueue("This reply is still waiting in the queue.", voice: .michael)
        try await wait(until: { SampleUI.startedRenders == 1 }, orFail: "the first reply was not generated")
        // Give the request time to reach the worker.
        try await Task.sleep(for: .milliseconds(50))
        speech.stop()
        try await Task.sleep(for: .milliseconds(2000))
        guard SampleUI.startedWorkers == 2 else { fail("a worker started after the stop") }
        speech.prepare()
        try await wait(until: { SampleUI.readyWorkers == 2 }, orFail: "the worker did not restart")
        try await Task.sleep(for: .milliseconds(2000))
        guard SampleUI.startedRenders == 1 else { fail("a reply stayed in the queue after the stop") }
        print("PASS reply being generated and the reply behind it are dropped")
    }
}
