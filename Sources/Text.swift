enum Reply {
    // A short label that starts with one of these is treated as a button or a control hint.
    // Capsules also reject the stricter list in acceptsCapsule. Small panels don't, because
    // those words start ordinary replies too, such as "Close enough, I think."
    static let controlFirstWords: Set = ["click", "press", "hold", "drag", "tap", "open", "show", "hide",
                                         "ask", "stop", "start", "share", "skydive"]

    static func words(_ text: String) -> [Substring] {
        text.split(whereSeparator: \.isWhitespace)
    }

    static func key(_ text: String) -> [String] {
        words(text.lowercased()).map { $0.filter { $0.isLetter || $0.isNumber } }
            .filter { !$0.isEmpty }
    }

    static func accept(_ text: String, capsule: Bool = false) -> String? {
        let clean = words(text).joined(separator: " ")
        let tokens = key(clean)
        guard !tokens.isEmpty, clean.count <= 4096 else { return nil }
        let label = tokens.joined(separator: " ")
        let states = ["skydive", "chatgpt", "thinking", "listening", "speaking", "working",
                      "recording", "connecting", "reconnecting", "starting", "waiting", "loading",
                      "paused", "stopped", "muted", "typing", "processing", "running", "idle",
                      "taking over", "take over", "click to talk", "ready", "ready to help",
                      "press esc to stop", "ask anything", "ask skydive", "start", "stop",
                      "pause", "resume", "cancel", "settings", "close", "send", "mute", "unmute"]
        let prefix = ["skydive is ", "skydive "].first { label.hasPrefix($0) } ?? ""
        let state = String(label.dropFirst(prefix.count))
        guard !states.contains(state), !state.hasPrefix("listening "),
              !state.hasPrefix("thinking "), !state.hasPrefix("working "),
              !state.hasPrefix("press esc "), !state.hasPrefix("waiting for "),
              !state.hasPrefix("controlling your "), !state.hasPrefix("click to stop"),
              !state.hasPrefix("connecting to ") else { return nil }
        if capsule {
            guard !clean.hasSuffix("…"), !clean.hasSuffix(".."),
                  acceptsCapsule(tokens, label: label) else { return nil }
            return clean
        }
        // Single-word labels are too often controls. Keep punctuated short answers.
        guard tokens.count > 1 || clean.last.map({ ".!?".contains($0) }) == true else { return nil }
        return clean
    }

    // Short labels can be either replies or controls. Favor common standalone
    // answers and reject recognizable action prompts and status constructions.
    private static func acceptsCapsule(_ words: [String], label: String) -> Bool {
        let first = words[0]
        if words.count == 1 {
            return ["yes", "no", "maybe", "sure", "absolutely", "correct", "true", "false",
                    "exactly", "definitely", "probably", "never", "always", "thanks", "hello",
                    "great", "why", "what", "how", "when"].contains(first) ||
                (first.count <= 6 && first.allSatisfy(\.isNumber))
        }
        guard !controlFirstWords.contains(first),
              !["pause", "resume", "allow", "cancel", "close", "enable", "disable", "retry", "mute",
                "unmute", "chatgpt", "recording", "loading", "processing", "connecting"].contains(first),
              !["try again", "new chat", "voice settings", "screen sharing", "sign in",
                "sign out", "learn more", "take control", "turn on", "turn off"].contains(label),
              !label.hasPrefix("turn on "), !label.hasPrefix("turn off ") else { return false }
        let statusSubjects = ["microphone", "screen", "window", "download", "upload", "file", "call",
                              "message", "connection", "recording", "sync"]
        let statusWords = ["off", "on", "ended", "sent", "saved", "locked", "shared", "muted",
                           "lost", "connected", "ready", "complete", "completed", "active", "use"]
        if words.contains(where: statusSubjects.contains) && words.contains(where: statusWords.contains) {
            return false
        }
        return !label.contains("new update") && !label.contains("next update") &&
            !label.contains("update available")
    }
}

/// Text identity deliberately excludes location and line wrapping.
struct Transcript {
    // Text that reappears within this many seconds never left the screen: a frame was missed.
    private static let longestMissedFrameGap = 1.6
    /// Everything read so far from the reply that was read last, including its earlier parts.
    private(set) var lastReply: String?
    private var pending = [String]()
    private var since = 0.0
    private var lastSeen = -Double.infinity
    private var samples = 0
    private var history: [(words: [String], time: Double, lastOnScreen: Double)] = []

    mutating func observe(_ text: String?, at now: Double, capsule: Bool = false) -> String? {
        guard let text, let clean = Reply.accept(text, capsule: capsule) else {
            pending = []
            samples = 0
            return nil
        }
        let raw = Reply.words(clean).filter { $0.contains { $0.isLetter || $0.isNumber } }
        let key = Reply.key(clean)
        let continuous = now - lastSeen <= Self.longestMissedFrameGap
        let common = continuous && now - lastSeen >= 0.3 ? zip(pending, key).prefix(while: ==).count : 0
        if pending != key || !continuous {
            since = now
            samples = 0
        }
        pending = key
        lastSeen = now
        samples += 1
        for index in history.indices where now - history[index].lastOnScreen <= Self.longestMissedFrameGap &&
            key.starts(with: history[index].words) {
            history[index].lastOnScreen = now
        }

        // Read a settled reply or a repeated, complete sentence before a growing tail.
        let end: Int
        if samples >= 3 && now - since >= 0.9 {
            end = raw.count
        } else if let index = raw.indices.prefix(common).last(where: {
            $0 >= 2 && $0 + 1 < raw.count && raw[$0].last.map { ".!?".contains($0) } == true
        }) {
            end = index + 1
        } else {
            return nil
        }

        let current = Array(key.prefix(end))
        history.removeAll { now - $0.time > 25 }
        if let index = history.firstIndex(where: { $0.words.starts(with: current) }) {
            history[index].time = now
            return nil
        }
        // Skip words already spoken only while that reply is still on screen and growing. A later
        // reply that happens to start the same way is read in full. Similar independent
        // replies (e.g. different numbers) must not be collapsed by fuzzy matching.
        let consumed = history.filter { $0.lastOnScreen == now && current.starts(with: $0.words) }
            .map(\.words.count).max() ?? 0
        history.removeAll { current.starts(with: $0.words) }
        history.append((current, now, now))
        let first = raw[consumed].startIndex
        let last = end == raw.count ? clean.endIndex : raw[end - 1].endIndex
        lastReply = String(clean[..<last])
        return String(clean[first..<last])
    }
}
