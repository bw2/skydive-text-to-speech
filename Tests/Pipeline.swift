import AVFoundation

/// Follow a generated popup through Vision, stabilization, the real worker and
/// WAV decoding. No screen, Accessibility session, speaker or audio file.
@main
enum Pipeline {
    static func main() async throws {
        var transcript = Transcript()
        let worker = try Kokoro(root: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        defer { worker.stop() }
        var spoken = [String]()
        for (index, tail) in ["The second", "The second line", "The second line is ready.",
                              "The second line is ready.", "The second line is ready."].enumerated() {
            let image = Fixture.image(["The first line is complete.", tail], offset: index * 12)
            let reading = try Detector.scan(image, scale: 2)
            guard let line = transcript.observe(reading.text, at: Double(index) * 0.5) else { continue }
            let wav = try await worker.render(line, voice: .heart)
            let decoder = try AVAudioPlayer(data: wav)
            precondition(decoder.duration > 0.3 && decoder.numberOfChannels == 1)
            print("Decoded", decoder.duration, "seconds for", line)
            spoken.append(line)
        }
        precondition(spoken.map(Reply.key) == [["the", "first", "line", "is", "complete"],
                                             ["the", "second", "line", "is", "ready"]])
        print("PASS streamed image to Kokoro WAV")
    }
}
