import FluidAudio
import Foundation

/// Offline Kokoro worker. JSON lines in, length-prefixed readiness or WAV replies out.
/// It is a separate program so that stopping it cancels speech at once, and so that a crash
/// in Apple's machine learning libraries can't take the app down.
@main
enum SpeechWorker {
    private struct Request: Decodable {
        var op: String?
        var voice: String?
        var text: String?
    }

    static func main() async throws {
        // Keep library messages off the binary channel.
        let channel = FileHandle(fileDescriptor: dup(STDOUT_FILENO))
        dup2(STDERR_FILENO, STDOUT_FILENO)
        guard CommandLine.arguments.count == 2 else { exit(2) }
        let models = URL(fileURLWithPath: CommandLine.arguments[1])
        let kokoro = KokoroAneManager(variant: .english, directory: models)
        try await kokoro.initialize()
        while let line = readLine() {
            let reply = await reply(to: line, kokoro: kokoro, models: models) ?? Data()
            try channel.write(contentsOf: withUnsafeBytes(of: UInt32(reply.count).bigEndian) { Data($0) } + reply)
        }
    }

    /// Returns nil for a request that can't be served.
    private static func reply(to line: String, kokoro: KokoroAneManager, models: URL) async -> Data? {
        guard let request = try? JSONDecoder().decode(Request.self, from: Data(line.utf8)) else { return nil }
        if request.op == "ready" { return Data("ready".utf8) }
        // Only installed voices. FluidAudio would try to download any other name.
        guard let voice = request.voice, voice.allSatisfy({ $0.isLetter || $0 == "_" }),
              FileManager.default.fileExists(atPath: models.path + "/kokoro-82m-coreml/ANE/\(voice).bin"),
              let text = request.text, text.contains(where: { $0.isLetter || $0.isNumber }), text.count <= 4096
        else { return nil }
        return try? await kokoro.synthesize(text: text, voice: voice)
    }
}
