import Combine
import ServiceManagement
import SwiftUI

@main
@MainActor
final class SkydiveVoiceApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    /// The App Store and GitHub versions have different names.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "this app"
    private let reader = Reader()
    private lazy var panel = VoicePanel(reader: reader)
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var iconUpdates: AnyCancellable?
    private var accessWatch: Task<Void, Error>?
    private var mouseDownTime: TimeInterval?
    private var lastCloseTime: TimeInterval = 0
#if SELF_UPDATING
    private var updates: Updates?
#endif

    static func main() {
        // A failed worker should surface as a write error, not terminate the UI.
        signal(SIGPIPE, SIG_IGN)
#if SAMPLE_UI_TEST
        SampleUI.forgetSavedSettings()
#endif
        let app = NSApplication.shared
        let delegate = SkydiveVoiceApp()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = item.button else { NSApp.terminate(nil); return }
        button.target = self
        button.action = #selector(statusClick(_:))
        button.sendAction(on: [.leftMouseDown, .leftMouseUp, .rightMouseUp])
        iconUpdates = reader.$enabled.combineLatest(reader.$needsAccess, reader.$error)
            .sink { enabled, needsAccess, error in
                let symbol = enabled ? "waveform.circle.fill" : "waveform.circle"
                let state: String
                if needsAccess { state = "Permissions needed" }
                else if error != nil { state = "Reading stopped" }
                else { state = enabled ? "Enabled" : "Disabled" }
                let label = "\(Self.name): \(state)"
                button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
                button.setAccessibilityLabel(label)
                button.toolTip = label
            }

        Task.detached(priority: .utility) { try? Detector.prepareTextRecognition() }
        reader.refreshAccess()
        // Granting access in Settings need not activate this menu bar app.
        accessWatch = Task { [reader] in
            while true {
                try await Task.sleep(for: .milliseconds(500))
                reader.refreshAccess()
            }
        }
        panel.delegate = self
#if SAMPLE_UI_TEST
        SampleUI.event("dashboard")
        Task { await SampleUI.run(reader, item: item, panel: panel) }
#endif
        if reader.needsAccess { reader.speech.prepare() }
#if SELF_UPDATING
        updates = Updates(reader: reader)
#endif
    }

    @objc private func statusClick(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .leftMouseDown {
            mouseDownTime = event?.timestamp
            return
        }
        defer { mouseDownTime = nil }
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            if panel.isVisible { panel.close() }
            let menu = NSMenu()
#if SELF_UPDATING
            if let updates {
                menu.addItem(withTitle: "Check for Updates…", action: #selector(Updates.checkForUpdates(_:)),
                             keyEquivalent: "").target = updates
            }
#endif
            menu.addItem(withTitle: "Quit \(Self.name)", action: #selector(NSApplication.terminate(_:)),
                         keyEquivalent: "q").target = NSApp
            menu.popUp(positioning: nil, at: .zero, in: button)
        } else if panel.isVisible {
            panel.close()
        } else if (mouseDownTime ?? .infinity) > lastCloseTime, let bar = button.window {
            reader.refreshAccess()
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(alignControls),
                                                       name: name, object: bar)
            }
            panel.setContentSize(panel.backdrop.fittingSize)
            alignControls()
            panel.makeKeyAndOrderFront(nil)
            button.highlight(true)
        }
    }

    @objc private func alignControls() {
        guard let button = item.button, let bar = button.window, let screen = bar.screen else { return }
        panel.align(under: bar.convertToScreen(button.convert(button.bounds, to: nil)), in: screen.visibleFrame)
    }

    func windowDidResize(_ notification: Notification) {
        if panel.isVisible { alignControls() }
    }

    func windowDidResignKey(_ notification: Notification) {
        if panel.isVisible { panel.close() }
    }

    func windowWillClose(_ notification: Notification) {
        item.button?.highlight(false)
        // Keep the panel delegate's resize notifications across reopenings.
        if let bar = item.button?.window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didMoveNotification, object: bar)
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResizeNotification, object: bar)
        }
        // The panel can lose focus on mouse-down before the icon gets mouse-up.
        lastCloseTime = NSApp.currentEvent?.timestamp ?? ProcessInfo.processInfo.systemUptime
    }

    func applicationDidBecomeActive(_ notification: Notification) { reader.refreshAccess() }
    func applicationWillTerminate(_ notification: Notification) {
        accessWatch?.cancel()
        reader.stop()
    }
}

// Moving an NSPopover also moves its centered arrow. Give the panel its own
// silhouette so the arrow can track the icon even when the body hits a screen edge.
final class VoicePanel: NSPanel {
    private static let arrowHeight: CGFloat = 10
    let backdrop = NSVisualEffectView()
    let controls: NSHostingView<VoiceControls>

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }

    init(reader: Reader) {
        controls = NSHostingView(rootView: VoiceControls(reader: reader))
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        contentView = backdrop
        controls.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: Self.arrowHeight),
            controls.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            controls.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor)
        ])
    }

    func align(under icon: NSRect, in visible: NSRect) {
        let x = icon.midX - (frame.width - VoiceControls.trailingWidth) / 2
        let left = max(visible.minX, min(x, visible.maxX - frame.width))
        setFrameTopLeftPoint(NSPoint(x: left, y: icon.minY))
        let tip = min(max(16, icon.midX - frame.minX), frame.width - 16)
        let height = Self.arrowHeight
        backdrop.maskImage = NSImage(size: frame.size, flipped: false) { rect in
            let y = rect.height - height
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: rect.width, height: y),
                         xRadius: 16, yRadius: 16).fill()
            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: tip - 14, y: y - 1))
            arrow.curve(to: NSPoint(x: tip, y: rect.height), controlPoint1: NSPoint(x: tip - 8, y: y),
                        controlPoint2: NSPoint(x: tip - 5, y: rect.height))
            arrow.curve(to: NSPoint(x: tip + 14, y: y - 1), controlPoint1: NSPoint(x: tip + 5, y: rect.height),
                        controlPoint2: NSPoint(x: tip + 8, y: y))
            arrow.fill()
            return true
        }
    }
}

/// A dropdown whose open menu starts with a heading. Titles must be unique.
private struct HeadedMenu: NSViewRepresentable {
    let name: String
    let titles: [String]
    @Binding var selectedTitle: String

    final class Coordinator: NSObject {
        let selection: Binding<String>
        init(_ selection: Binding<String>) { self.selection = selection }

        @objc func select(_ menu: NSPopUpButton) {
            guard let title = menu.titleOfSelectedItem else { return }
            selection.wrappedValue = title
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($selectedTitle) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let menu = NSPopUpButton()
        menu.autoenablesItems = false
        let header = NSMenuItem.sectionHeader(title: "Select \(name.lowercased()):")
        header.isEnabled = false
        menu.menu?.addItem(header)
        menu.addItems(withTitles: titles)
        // The longer heading belongs only to the open menu.
        menu.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        menu.setAccessibilityLabel(name)
        menu.target = context.coordinator
        menu.action = #selector(Coordinator.select(_:))
        return menu
    }

    func updateNSView(_ menu: NSPopUpButton, context: Context) {
        menu.selectItem(withTitle: selectedTitle)
    }
}

/// Pause and replay, to the right of the bars.
private struct PlaybackButtons: View {
    @ObservedObject var reader: Reader
    @ObservedObject var speech: Speech

    var body: some View {
        button(speech.isPaused ? "Resume" : "Pause", speech.isPaused ? "play.fill" : "pause.fill",
               enabled: speech.isSpeaking, action: speech.togglePause)
        button("Replay Last Reply", "arrow.counterclockwise",
               enabled: reader.lastReply != nil, action: reader.replayLastReply)
    }

    private func button(_ title: String, _ symbol: String, enabled: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: VoiceControls.columnWidth, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(title)
        .help(title)
#if SAMPLE_UI_TEST
        .background(SampleAnchor(title: title, symbol: symbol, tint: .clear, opacity: enabled ? 1 : 0.35))
#endif
    }
}

/// macOS keeps this setting, and it can also be changed in System Settings.
private struct OpenAtLoginToggle: View {
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: change))
            .toggleStyle(.checkbox)
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                opensAtLogin = SMAppService.mainApp.status == .enabled
            }
    }

    private func change(_ open: Bool) {
#if SAMPLE_UI_TEST
        return  // The test app must never open at login.
#else
        do {
            if open { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSSound.beep()
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
        // macOS asks for approval if the user turned this off in System Settings before.
        if open && !opensAtLogin { SMAppService.openSystemSettingsLoginItems() }
#endif
    }
}

private struct SpeechBars: View {
    @ObservedObject var speech: Speech
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let active = !speech.levels.isEmpty
        let samples = Array(repeating: CGFloat.zero, count: Speech.barCount - speech.levels.count) + speech.levels
        HStack(spacing: 0) {
            ForEach(0..<Speech.barCount, id: \.self) { i in
                let height = reduceMotion ? CGFloat([6, 10, 15, 8][i % 4]) : 4 + 12 * samples[i]
                Capsule()
                    .fill(active ? Color.primary : Color.secondary.opacity(0.5))
                    .frame(width: 2.5, height: active ? height : 2.5)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 18)
        .animation(active && !reduceMotion ? .easeInOut(duration: 0.08) : nil, value: samples)
        .accessibilityHidden(true)
#if SAMPLE_UI_TEST
        .onChange(of: speech.levels, initial: true) { _, levels in SampleUI.barLevels = levels }
#endif
    }
}

struct VoiceControls: View {
    @ObservedObject var reader: Reader
    private static let spacing: CGFloat = 8
    private static let buttonWidth: CGFloat = 36
    static let columnWidth: CGFloat = 44
    /// The bars, pause and replay, to the right of the main button.
    static let trailingWidth = 3 * (spacing + columnWidth)

    private var speedTitle: String { reader.speed.formatted(.number.precision(.fractionLength(0...2))) + "×" }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: Self.spacing) {
                let title = reader.enabled ? "Disable Voice" : "Enable Voice"
                let symbol = reader.enabled ? "stop.fill" : "speaker.wave.2.fill"
                let tint: Color = reader.enabled ? .black : .gray
                let opacity = reader.needsAccess ? 0.6 : 1.0
                let hint = reader.needsAccess ? "Ask macOS for permission to read Skydive's replies on the screen."
                    : (reader.enabled ? "Stop reading and cancel queued speech."
                       : "Read Skydive replies aloud. Short replies can look like status messages or controls.")
                Button(action: reader.toggle) {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(tint, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 1))
                        .frame(width: Self.buttonWidth, height: Self.buttonWidth)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .opacity(opacity)
                .accessibilityLabel(title)
                .accessibilityHint(hint)
                .help(title + " — " + hint)
#if SAMPLE_UI_TEST
                .background(SampleAnchor(title: title, symbol: symbol, tint: tint, opacity: opacity))
#endif

                SpeechBars(speech: reader.speech).frame(width: Self.columnWidth)
#if SAMPLE_UI_TEST
                    .background(MeterAnchor())
#endif

                PlaybackButtons(reader: reader, speech: reader.speech)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: Self.spacing) {
                    Text("Speed:").frame(width: Self.columnWidth, alignment: .leading)
                    // A step argument would draw a tick mark for each step.
                    Slider(value: Binding(get: { reader.speed }, set: { reader.speed = ($0 * 20).rounded() / 20 }),
                           in: Speech.speeds)
                        .accessibilityLabel("Speed")
                        .accessibilityValue(speedTitle)
#if SAMPLE_UI_TEST
                        .background(SampleAnchor(title: "Speed", symbol: "", tint: .clear, opacity: 1))
#endif
                    Text(speedTitle)
                        .monospacedDigit()
                        .frame(width: Self.columnWidth, alignment: .trailing)
                        .accessibilityHidden(true)
                }
                HStack(spacing: Self.spacing) {
                    Text("Voice:").frame(width: Self.columnWidth, alignment: .leading)
                    HeadedMenu(name: "Voice", titles: Voice.allCases.map(\.label), selectedTitle: Binding(
                        get: { reader.voice.label },
                        set: { title in reader.voice = Voice.allCases.first { $0.label == title } ?? reader.voice }))
                }
                OpenAtLoginToggle()
            }
            .frame(width: Self.buttonWidth + Self.trailingWidth)

            if reader.needsAccess {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Permissions needed", systemImage: "lock.shield")
                        .font(.headline)
                    Text("1. Click the gray **speaker**. macOS asks for permission, and System Settings opens.")
                    Text("2. In **Privacy & Security → Screen & System Audio Recording**, turn on **\(SkydiveVoiceApp.name)**.")
                    Text("3. Voice starts automatically when access is granted.")
                    Text("If the app isn’t listed, click **+**, choose **\(SkydiveVoiceApp.name)**, then click **Open**. Reopen the app if macOS asks.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 300, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
#if SAMPLE_UI_TEST
                .onAppear { SampleUI.guidanceVisible = true }
                .onDisappear { SampleUI.guidanceVisible = false }
#endif
            } else if let error = reader.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .frame(width: 300, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
#if SAMPLE_UI_TEST
                    .onAppear { SampleUI.errorVisible = true }
                    .onDisappear { SampleUI.errorVisible = false }
#endif
            }
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}
