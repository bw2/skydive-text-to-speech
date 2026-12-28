import AppKit
import ScreenCaptureKit

enum Input {
    // Public nonprompting preflight. Only enumerate windows while Voice is enabled.
    @MainActor
    static func hasScreenAccess() -> Bool {
#if SAMPLE_UI_TEST
        return SampleUI.authorized
#else
        return CGPreflightScreenCaptureAccess()
#endif
    }

    /// macOS refuses to capture windows during this time.
    static func screenIsLockedOrAsleep() -> Bool {
#if SAMPLE_UI_TEST
        return false
#else
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool == true || CGDisplayIsAsleep(CGMainDisplayID()) != 0
#endif
    }

    // Only a user click asks for access. Asking also adds the app to the list in Settings. macOS
    // shows its own question only the first time, so open that list as well.
    @MainActor
    static func requestScreenAccess() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
#if SAMPLE_UI_TEST
        SampleUI.requestAccess()
        SampleUI.open(url)
#else
        CGRequestScreenCaptureAccess()
        NSWorkspace.shared.open(url)
#endif
    }

    // Keep synchronous Vision work outside the UI actor. Never cache a capture
    // handle across passes. The preferred ID only reorders newly eligible windows.
    static func ocr(preferred: inout CGWindowID?) async throws -> Reading? {
#if SAMPLE_UI_TEST
        let windows = try await SampleUI.windows()
        let ids = windows.indices.map { CGWindowID($0) }
#else
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let windows = content.windows.filter {
            Scope.window(owner: $0.owningApplication?.bundleIdentifier, visible: $0.isOnScreen,
                         layer: Int($0.windowLayer), title: $0.title, size: $0.frame.size)
        }
        let ids = windows.map(\.windowID)
#endif
        var order = Array(windows.indices)
        if let id = preferred, let index = ids.firstIndex(of: id) {
            order.remove(at: index)
            order.insert(index, at: 0)
        } else {
            preferred = nil
        }

        var fallback: Reading?
        var captureFailure: Error?
        var captured = false
        for index in order {
            try Task.checkCancellation()
            let window = windows[index]
#if SAMPLE_UI_TEST
            let image = window
            let scale: CGFloat = 2
#else
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let size = window.frame.size
            let scale = min(2, 4096 / max(size.width, size.height))
            let config = SCStreamConfiguration()
            config.width = Int(size.width * scale)
            config.height = Int(size.height * scale)
            config.showsCursor = false
            config.capturesAudio = false
            config.ignoreShadowsSingleWindow = true
            if #available(macOS 14.2, *) { config.includeChildWindows = false }
            let image: CGImage
            do {
                image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            } catch {
                // A transient panel can disappear between enumeration and capture.
                captureFailure = error
                continue
            }
#endif
            captured = true
            try Task.checkCancellation()
            let result = try Detector.scan(image, scale: scale)
            guard result.text != nil else { continue }
            if result.isCapsule {
                if fallback == nil { fallback = result }
                continue
            }
            preferred = ids[index]
            return result
        }
        if !captured, let captureFailure { throw captureFailure }
        return fallback
    }
}
