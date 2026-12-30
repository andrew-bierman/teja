import AppKit
import SwiftUI
import UniformTypeIdentifiers

// From the macOS 27 SDK `@State` is a macro whose compiler plugin ships only with Xcode, and Homebrew
// builds with the Command Line Tools. The alias selects the property wrapper, which needs no plugin.
private typealias ViewState<Value> = SwiftUI.State<Value>

struct Preferences: Codable {
    var gap: Int
    var padding: Int
    var animationMs: Int
    var stacked: Bool
    var color: String
    var opacity: Int
    var preview: Bool
    var titleDelay: Int
    var retileNativeSnap: Bool
    var autoFloatManual: Bool
    var resizeNeighbors: Bool
    var fitOversize: Bool
    var floatOversize: Bool
    var restoreLayouts: Bool
    var retileOnDisplayChange: Bool
    var tileAllApps: Bool
}

struct Shortcut: Codable, Identifiable {
    let id: String
    let label: String
    var chord: String
}

struct AppRule: Codable, Identifiable {
    let id: String
    let name: String
    var enabled: Bool
    var titles: String
    var small: Bool
    var width: Int
    var height: Int
}

struct Defaults: Codable {
    let preferences: Preferences
    let shortcuts: [Shortcut]
    let rules: [AppRule]
}

struct Settings: Codable {
    var preferences: Preferences
    var shortcuts: [Shortcut]
    var rules: [AppRule]
    let focusedStatus: String
    let focusedApp: String?
    let focusedTitle: String?
    let defaults: Defaults?
    var resetDefaults: Bool?
}

struct CheatsheetPayload: Codable {
    let shortcuts: [Shortcut]
}

@main
struct TejaSettings: App {
    enum Mode {
        case settings(Settings)
        case cheatsheet([Shortcut])
    }

    @NSApplicationDelegateAdaptor(SettingsDelegate.self) private var delegate
    private let mode: Mode

    init() {
        if let idx = CommandLine.arguments.firstIndex(of: "--render-demo") {
            let dir = idx + 1 < CommandLine.arguments.count ? CommandLine.arguments[idx + 1] : "assets"
            DemoRenderer.render(to: dir)
            exit(0)
        }
        guard let line = readLine() else { exit(2) }
        let data = Data(line.utf8)
        let isCheck = CommandLine.arguments.contains("--check")
        if CommandLine.arguments.contains("--cheatsheet") {
            guard let payload = try? JSONDecoder().decode(CheatsheetPayload.self, from: data) else {
                exit(2)
            }
            if isCheck {
                guard let output = try? JSONEncoder().encode(payload) else { exit(2) }
                FileHandle.standardOutput.write(output)
                exit(0)
            }
            mode = .cheatsheet(payload.shortcuts)
        } else {
            guard let settings = try? JSONDecoder().decode(Settings.self, from: data) else {
                exit(2)
            }
            if isCheck {
                guard let output = try? JSONEncoder().encode(settings) else { exit(2) }
                FileHandle.standardOutput.write(output)
                exit(0)
            }
            mode = .settings(settings)
        }
    }

    var body: some Scene {
        Window(windowTitle, id: "teja-settings") {
            switch mode {
            case .settings(let initial):
                SettingsView(initial: initial)
                    .frame(minWidth: 460, minHeight: 370)
            case .cheatsheet(let shortcuts):
                CheatsheetView(shortcuts: shortcuts)
                    .frame(minWidth: 440, minHeight: 420)
            }
        }
        .defaultSize(width: 520, height: 540)
    }

    private var windowTitle: String {
        switch mode {
        case .settings: "Teja Settings"
        case .cheatsheet: "Teja Shortcuts"
        }
    }
}

final class SettingsDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

enum SettingsTab: Hashable {
    case layout, shortcuts, rules
}

struct SettingsView: View {
    @ViewState private var draft: Settings
    @ViewState private var selectedApp: String?
    @ViewState private var selectedTab: SettingsTab
    @ViewState private var showResetAlert = false

    init(initial: Settings, tab: SettingsTab = .layout) {
        // Each settings process opens one editing session from Hammerspoon's current settings.
        _draft = State(initialValue: initial)
        let defaultApp = initial.rules.contains(where: { $0.id == initial.focusedApp })
            ? initial.focusedApp
            : initial.rules.first?.id
        _selectedApp = State(initialValue: defaultApp)
        _selectedTab = State(initialValue: tab)
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selectedTab) {
                layout.tabItem { Label("Layout", systemImage: "rectangle.split.2x1") }
                    .tag(SettingsTab.layout)
                keyboard.tabItem { Label("Shortcuts", systemImage: "keyboard") }
                    .tag(SettingsTab.shortcuts)
                rules.tabItem { Label("Float Rules", systemImage: "line.3.horizontal.decrease") }
                    .tag(SettingsTab.rules)
            }
            Divider()
            HStack {
                if draft.defaults != nil {
                    Button("Reset to Defaults") { showResetAlert = true }
                }
                Spacer()
                Button("Cancel") { NSApp.terminate(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Apply") {
                    guard let output = try? JSONEncoder().encode(draft) else { return }
                    FileHandle.standardOutput.write(output)
                    NSApp.terminate(nil)
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .alert("Reset all settings to defaults?", isPresented: $showResetAlert) {
            Button("Reset", role: .destructive) {
                guard let defaults = draft.defaults else { return }
                draft.preferences = defaults.preferences
                draft.shortcuts = defaults.shortcuts
                draft.rules = defaults.rules
                draft.resetDefaults = true
                if !draft.rules.contains(where: { $0.id == selectedApp }) {
                    selectedApp = draft.rules.first?.id
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Layout, shortcuts, and float rules will reset when you click Apply.")
        }
    }

    private var layout: some View {
        Form {
            Section("Layout") {
                Picker("Default split", selection: $draft.preferences.stacked) {
                    Text("Left / right").tag(false)
                    Text("Top / bottom").tag(true)
                }
                Stepper("Tile gap: \(draft.preferences.gap) pt", value: $draft.preferences.gap, in: 0...64)
                Stepper("Screen padding: \(draft.preferences.padding) pt", value: $draft.preferences.padding, in: 0...100)
                Toggle("Retile around macOS snaps", isOn: $draft.preferences.retileNativeSnap)
                Toggle("Resize adjacent tiles", isOn: $draft.preferences.resizeNeighbors)
                Toggle("Retile when displays change", isOn: $draft.preferences.retileOnDisplayChange)
                Toggle("Restore layout on reload", isOn: $draft.preferences.restoreLayouts)
            }
            Section("Motion") {
                Stepper(draft.preferences.animationMs == 0 ? "Move animation: Off" : "Move animation: \(draft.preferences.animationMs) ms",
                        value: $draft.preferences.animationMs, in: 0...280, step: 40)
            }
            Section("Drag preview") {
                Toggle("Show preview", isOn: $draft.preferences.preview)
                ColorPicker("Highlight color", selection: highlightColor, supportsOpacity: false)
                LabeledContent("Fill opacity") {
                    Slider(value: opacity, in: 0...100, step: 1)
                        .accessibilityLabel("Fill opacity")
                    Text("\(draft.preferences.opacity)%").monospacedDigit()
                }
            }
            Section("Floating") {
                Toggle("Float manually moved windows", isOn: $draft.preferences.autoFloatManual)
                Toggle("Try a larger tile when needed", isOn: $draft.preferences.fitOversize)
                Toggle("Float windows that cannot fit", isOn: $draft.preferences.floatOversize)
            }
        }
        .formStyle(.grouped)
    }

    private static let hyprlandPreset: [String: String] = [
        "focus_left": "alt+h",
        "focus_down": "alt+j",
        "focus_up": "alt+k",
        "focus_right": "alt+l",
        "swap_left": "alt+shift+h",
        "swap_down": "alt+shift+j",
        "swap_up": "alt+shift+k",
        "swap_right": "alt+shift+l",
        "snap_left": "ctrl+alt+left",
        "snap_down": "ctrl+alt+down",
        "snap_up": "ctrl+alt+up",
        "snap_right": "ctrl+alt+right",
        "snap_maximize": "alt+f",
        "snap_center": "ctrl+alt+c",
        "display_next": "alt+shift+m",
        "float": "alt+v",
        "split": "alt+s",
        "retile": "ctrl+alt+shift+r",
        "pause": "ctrl+alt+shift+p",
        "settings": "ctrl+alt+shift+o",
        "swap": "ctrl+alt+shift+s",
        "space_new": "alt+shift+n",
        "space_prev": "ctrl+alt+cmd+h",
        "space_next": "ctrl+alt+cmd+l",
        "cheatsheet": "ctrl+alt+shift+k",
        "goto_space_1": "alt+1",
        "goto_space_2": "alt+2",
        "goto_space_3": "alt+3",
        "goto_space_4": "alt+4",
        "goto_space_5": "alt+5",
        "space_1": "alt+shift+1",
        "space_2": "alt+shift+2",
        "space_3": "alt+shift+3",
        "space_4": "alt+shift+4",
        "space_5": "alt+shift+5",
    ]

    private static let omarchyPreset: [String: String] = [
        "focus_left": "alt+left",
        "focus_down": "alt+down",
        "focus_up": "alt+up",
        "focus_right": "alt+right",
        "swap_left": "alt+shift+left",
        "swap_down": "alt+shift+down",
        "swap_up": "alt+shift+up",
        "swap_right": "alt+shift+right",
        "snap_left": "ctrl+alt+left",
        "snap_down": "ctrl+alt+down",
        "snap_up": "ctrl+alt+up",
        "snap_right": "ctrl+alt+right",
        "snap_maximize": "alt+f",
        "snap_center": "ctrl+alt+c",
        "display_next": "alt+shift+m",
        "float": "alt+t",
        "split": "alt+j",
        "retile": "ctrl+alt+shift+r",
        "pause": "ctrl+alt+shift+p",
        "settings": "ctrl+alt+shift+o",
        "swap": "ctrl+alt+shift+s",
        "space_new": "alt+shift+n",
        "space_prev": "ctrl+alt+cmd+left",
        "space_next": "ctrl+alt+cmd+right",
        "cheatsheet": "alt+k",
        "goto_space_1": "alt+1",
        "goto_space_2": "alt+2",
        "goto_space_3": "alt+3",
        "goto_space_4": "alt+4",
        "goto_space_5": "alt+5",
        "space_1": "alt+shift+1",
        "space_2": "alt+shift+2",
        "space_3": "alt+shift+3",
        "space_4": "alt+shift+4",
        "space_5": "alt+shift+5",
    ]

    private static let defaultPreset: [String: String] = [
        "focus_left": "alt+left",
        "focus_down": "alt+down",
        "focus_up": "alt+up",
        "focus_right": "alt+right",
        "swap_left": "alt+shift+left",
        "swap_down": "alt+shift+down",
        "swap_up": "alt+shift+up",
        "swap_right": "alt+shift+right",
        "snap_left": "ctrl+alt+left",
        "snap_down": "ctrl+alt+down",
        "snap_up": "ctrl+alt+up",
        "snap_right": "ctrl+alt+right",
        "snap_maximize": "ctrl+alt+return",
        "snap_center": "ctrl+alt+c",
        "display_next": "ctrl+alt+shift+m",
        "float": "ctrl+alt+shift+f",
        "split": "ctrl+alt+shift+d",
        "retile": "ctrl+alt+shift+r",
        "pause": "ctrl+alt+shift+p",
        "settings": "ctrl+alt+shift+o",
        "swap": "ctrl+alt+shift+s",
        "space_new": "ctrl+alt+shift+n",
        "space_prev": "ctrl+alt+cmd+left",
        "space_next": "ctrl+alt+cmd+right",
        "cheatsheet": "ctrl+alt+shift+k",
        "goto_space_1": "",
        "goto_space_2": "",
        "goto_space_3": "",
        "goto_space_4": "",
        "goto_space_5": "",
        "space_1": "alt+shift+1",
        "space_2": "alt+shift+2",
        "space_3": "alt+shift+3",
        "space_4": "alt+shift+4",
        "space_5": "alt+shift+5",
    ]

    private func applyShortcutPreset(_ mapping: [String: String]) {
        for index in draft.shortcuts.indices {
            if let chord = mapping[draft.shortcuts[index].id] {
                draft.shortcuts[index].chord = chord
            }
        }
    }

    private var keyboard: some View {
        Form {
            Section("Presets") {
                HStack {
                    Button("Default (Arrows)") { applyShortcutPreset(Self.defaultPreset) }
                    Button("Omarchy") { applyShortcutPreset(Self.omarchyPreset) }
                    Button("Hyprland (h/j/k/l)") { applyShortcutPreset(Self.hyprlandPreset) }
                }
            }
            Section {
                ForEach($draft.shortcuts) { $shortcut in
                    TextField(shortcut.label, text: $shortcut.chord, prompt: Text("Off"))
                        .textFieldStyle(.roundedBorder)
                }
            } footer: {
                Text("Use a chord like ctrl+alt+left. Clear a field to disable that shortcut.")
            }
        }
        .formStyle(.grouped)
    }

    private var rules: some View {
        let optOut = draft.preferences.tileAllApps
        let listRules = draft.rules.filter { optOut ? !$0.enabled : $0.enabled }
        return Form {
            Section {
                Picker("Mode", selection: $draft.preferences.tileAllApps) {
                    Text("Tile all apps").tag(true)
                    Text("Only chosen apps").tag(false)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(optOut
                     ? "Tiles every regular app except the ignored list below and built-in utilities."
                     : "Only tiles the apps listed below; everything else stays floating.")
            }
            Section(optOut ? "Ignored apps" : "Tiled apps") {
                if listRules.isEmpty {
                    Text(optOut ? "No ignored apps yet." : "No tiled apps selected.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(listRules) { rule in
                        HStack {
                            Button(rule.name) { selectedApp = rule.id }
                                .buttonStyle(.plain)
                            Spacer()
                            Button("Remove") {
                                if let i = draft.rules.firstIndex(where: { $0.id == rule.id }) {
                                    draft.rules[i].enabled = optOut
                                    selectedApp = rule.id
                                }
                            }
                            .controlSize(.small)
                            .help(optOut ? "Stop ignoring \(rule.name) and tile it" : "Stop tiling \(rule.name)")
                        }
                    }
                }
                Button(optOut ? "+ Ignore App…" : "+ Tile App…") {
                    addApplication(defaultEnabled: !optOut)
                }
            }
            Section("Focused window") {
                Text(draft.focusedStatus)
                if let title = draft.focusedTitle, !title.isEmpty {
                    Text("Title: \(title)")
                        .foregroundStyle(.secondary)
                    if let appId = draft.focusedApp,
                       let index = draft.rules.firstIndex(where: { $0.id == appId }) {
                        Button("Float windows with this title") {
                            selectedApp = appId
                            let existing = draft.rules[index].titles
                                .split(whereSeparator: \.isNewline)
                                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                            if !existing.contains(title.lowercased()) {
                                let current = draft.rules[index].titles.trimmingCharacters(in: .whitespacesAndNewlines)
                                draft.rules[index].titles = current.isEmpty ? title : "\(current)\n\(title)"
                            }
                        }
                    }
                }
                Stepper("New window grace: \(draft.preferences.titleDelay) ms",
                        value: $draft.preferences.titleDelay, in: 0...3000, step: 50)
            }
            Section("Per-app window rules") {
                HStack {
                    Picker("App", selection: $selectedApp) {
                        ForEach(draft.rules) { rule in Text(rule.name).tag(Optional(rule.id)) }
                    }
                    Button("Add App…") {
                        addApplication(defaultEnabled: !optOut)
                    }
                }
                if let index = draft.rules.firstIndex(where: { $0.id == selectedApp }) {
                    Toggle("Tile this app", isOn: $draft.rules[index].enabled)
                    TextField("Float titles containing", text: $draft.rules[index].titles,
                              prompt: Text("One phrase per line"), axis: .vertical)
                        .lineLimit(3...6)
                    Toggle("Float small new windows", isOn: $draft.rules[index].small)
                    if draft.rules[index].small {
                        Stepper("Maximum width: \(draft.rules[index].width) pt",
                                value: $draft.rules[index].width, in: 100...3000, step: 20)
                        Stepper("Maximum height: \(draft.rules[index].height) pt",
                                value: $draft.rules[index].height, in: 100...3000, step: 20)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func addApplicationURL(_ url: URL, defaultEnabled: Bool) {
        guard let bundleId = Bundle(url: url)?.bundleIdentifier,
              !bundleId.isEmpty else {
            return
        }
        if let existing = draft.rules.firstIndex(where: { $0.id == bundleId }) {
            draft.rules[existing].enabled = defaultEnabled
            selectedApp = bundleId
            return
        }
        let rawName = FileManager.default.displayName(atPath: url.path)
        let name = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName
        draft.rules.append(AppRule(
            id: bundleId,
            name: name.isEmpty ? bundleId : name,
            enabled: defaultEnabled,
            titles: "",
            small: false,
            width: 520,
            height: 400
        ))
        draft.rules.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        selectedApp = bundleId
    }

    private func addApplication(defaultEnabled: Bool) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose an application to configure in Teja."
        NSApp.activate()
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url {
                    addApplicationURL(url, defaultEnabled: defaultEnabled)
                }
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            addApplicationURL(url, defaultEnabled: defaultEnabled)
        }
    }

    private var opacity: Binding<Double> {
        Binding(get: { Double(draft.preferences.opacity) }, set: { draft.preferences.opacity = Int($0) })
    }

    private var highlightColor: Binding<Color> {
        Binding {
            let hex = UInt32(draft.preferences.color.dropFirst(), radix: 16) ?? 0x59b8ff
            return Color(red: Double((hex >> 16) & 255) / 255,
                         green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
        } set: { value in
            guard let color = NSColor(value).usingColorSpace(.sRGB) else { return }
            draft.preferences.color = String(format: "#%02x%02x%02x",
                                              Int((color.redComponent * 255).rounded()),
                                              Int((color.greenComponent * 255).rounded()),
                                              Int((color.blueComponent * 255).rounded()))
        }
    }
}

struct CheatsheetView: View {
    let shortcuts: [Shortcut]
    @ViewState private var query = ""

    private var filtered: [Shortcut] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return shortcuts }
        return shortcuts.filter {
            $0.label.localizedCaseInsensitiveContains(trimmed)
                || $0.chord.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Filter shortcuts…", text: $query)
                    .textFieldStyle(.plain)
                Button("Close") { NSApp.terminate(nil) }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            List(filtered) { item in
                HStack {
                    Text(item.label)
                    Spacer()
                    Text(formatChord(item.chord))
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(item.chord.isEmpty ? .secondary : .primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.secondary.opacity(0.14))
                        )
                }
                .padding(.vertical, 2)
            }
            .listStyle(.inset)
            Divider()
            HStack {
                Text("Press Esc to close")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func formatChord(_ chord: String) -> String {
        let trimmed = chord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Off" }
        let symbols: [String: String] = [
            "ctrl": "⌃", "alt": "⌥", "shift": "⇧", "cmd": "⌘",
            "left": "←", "right": "→", "up": "↑", "down": "↓",
            "return": "↩",
        ]
        return trimmed
            .lowercased()
            .split(separator: "+")
            .map { symbols[String($0)] ?? String($0).uppercased() }
            .joined()
    }
}

enum DemoRenderer {
    static func render(to directory: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let dirURL = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let samplePrefs = Preferences(
            gap: 8, padding: 12, animationMs: 120, stacked: false,
            color: "#c85a3a", opacity: 22, preview: true, titleDelay: 650,
            retileNativeSnap: true, autoFloatManual: false, resizeNeighbors: true,
            fitOversize: true, floatOversize: true, restoreLayouts: true,
            retileOnDisplayChange: true, tileAllApps: true
        )
        let sampleShortcuts: [Shortcut] = [
            Shortcut(id: "focus_left", label: "Focus left", chord: "alt+left"),
            Shortcut(id: "focus_right", label: "Focus right", chord: "alt+right"),
            Shortcut(id: "swap_left", label: "Swap left", chord: "alt+shift+left"),
            Shortcut(id: "snap_left", label: "Snap window left half", chord: "ctrl+alt+left"),
            Shortcut(id: "snap_right", label: "Snap window right half", chord: "ctrl+alt+right"),
            Shortcut(id: "snap_maximize", label: "Maximize window", chord: "alt+f"),
            Shortcut(id: "float", label: "Float or tile focused window", chord: "alt+t"),
            Shortcut(id: "space_new", label: "Send window to new Desktop", chord: "alt+shift+n"),
            Shortcut(id: "goto_space_1", label: "Switch to Desktop 1", chord: "alt+1"),
            Shortcut(id: "space_1", label: "Send window to Desktop 1", chord: "alt+shift+1"),
            Shortcut(id: "cheatsheet", label: "Show shortcuts cheatsheet", chord: "alt+k"),
        ]
        let sampleRules: [AppRule] = [
            AppRule(id: "com.apple.systempreferences", name: "System Settings", enabled: false, titles: "", small: false, width: 520, height: 400),
            AppRule(id: "com.google.Chrome", name: "Google Chrome", enabled: true, titles: "Google Meet\nDevTools", small: false, width: 520, height: 400),
            AppRule(id: "com.mitchellh.ghostty", name: "Ghostty", enabled: true, titles: "", small: false, width: 520, height: 400),
            AppRule(id: "com.tinyspeck.slackmacgap", name: "Slack", enabled: true, titles: "Huddle", small: false, width: 520, height: 400),
            AppRule(id: "us.zoom.xos", name: "Zoom", enabled: false, titles: "", small: false, width: 520, height: 400),
        ]
        let sampleSettings = Settings(
            preferences: samplePrefs,
            shortcuts: sampleShortcuts,
            rules: sampleRules,
            focusedStatus: "Tiled in left column",
            focusedApp: "com.google.Chrome",
            focusedTitle: "Google Meet - Weekly Sync",
            defaults: Defaults(preferences: samplePrefs, shortcuts: sampleShortcuts, rules: sampleRules),
            resetDefaults: false
        )

        let rulesCard = renderWindowCard(
            title: "Teja Settings",
            content: SettingsView(initial: sampleSettings, tab: .rules),
            contentSize: CGSize(width: 520, height: 560)
        )
        let cheatsheetCard = renderWindowCard(
            title: "Teja Shortcuts",
            content: CheatsheetView(shortcuts: sampleShortcuts),
            contentSize: CGSize(width: 440, height: 460)
        )
        let layoutCard = renderWindowCard(
            title: "Teja Settings",
            content: SettingsView(initial: sampleSettings, tab: .layout),
            contentSize: CGSize(width: 500, height: 540)
        )
        let desktopCard = renderTilingDesktopCard(size: CGSize(width: 720, height: 480))

        saveComposite(
            to: dirURL.appendingPathComponent("teja-settings.jpg"),
            canvasSize: CGSize(width: 1440, height: 860),
            left: (rulesCard, CGRect(x: 110, y: 120, width: 560, height: 620)),
            right: (cheatsheetCard, CGRect(x: 760, y: 170, width: 500, height: 520))
        )
        saveComposite(
            to: dirURL.appendingPathComponent("teja-hero.jpg"),
            canvasSize: CGSize(width: 1440, height: 860),
            left: (desktopCard, CGRect(x: 75, y: 175, width: 730, height: 510)),
            right: (layoutCard, CGRect(x: 845, y: 135, width: 520, height: 590))
        )
    }

    private static func renderView<V: View>(_ view: V, size: CGSize) -> NSImage {
        let rect = NSRect(origin: .zero, size: size)
        NSApp.appearance = NSAppearance(named: .aqua)
        let root = view
            .frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, .light)
        let hosting = NSHostingView(rootView: root)
        hosting.frame = rect
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = hosting
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        let rep = hosting.bitmapImageRepForCachingDisplay(in: rect)!
        rep.size = size
        hosting.cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    private static func renderWindowCard<V: View>(title: String, content: V, contentSize: CGSize) -> NSImage {
        let titleHeight: CGFloat = 34
        let totalSize = CGSize(width: contentSize.width, height: contentSize.height + titleHeight)
        let renderedContent = renderView(content, size: contentSize)
        return NSImage(size: totalSize, flipped: false) { bounds in
            let path = NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12)
            path.addClip()
            NSColor.windowBackgroundColor.setFill()
            bounds.fill()

            renderedContent.draw(in: NSRect(x: 0, y: 0, width: contentSize.width, height: contentSize.height))

            let barRect = NSRect(x: 0, y: contentSize.height, width: totalSize.width, height: titleHeight)
            NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
            barRect.fill()

            NSColor(calibratedWhite: 0.86, alpha: 1).setFill()
            NSRect(x: 0, y: contentSize.height, width: totalSize.width, height: 1).fill()

            let dots: [(CGFloat, NSColor)] = [
                (16, NSColor(calibratedRed: 1.0, green: 0.37, blue: 0.34, alpha: 1)),
                (36, NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.18, alpha: 1)),
                (56, NSColor(calibratedRed: 0.15, green: 0.79, blue: 0.25, alpha: 1)),
            ]
            for (x, color) in dots {
                color.setFill()
                NSBezierPath(ovalIn: NSRect(x: x, y: contentSize.height + 11, width: 12, height: 12)).fill()
            }

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor(calibratedWhite: 0.22, alpha: 1),
            ]
            let attrTitle = NSAttributedString(string: title, attributes: attrs)
            let tSize = attrTitle.size()
            attrTitle.draw(at: NSPoint(x: (totalSize.width - tSize.width) / 2, y: contentSize.height + (titleHeight - tSize.height) / 2))

            NSColor(calibratedWhite: 0.78, alpha: 0.7).setStroke()
            let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
            border.lineWidth = 1
            border.stroke()
            return true
        }
    }

    private static func renderTilingDesktopCard(size: CGSize) -> NSImage {
        NSImage(size: size, flipped: false) { bounds in
            let outer = NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14)
            outer.addClip()

            let wallpaper = NSGradient(colors: [
                NSColor(calibratedRed: 0.94, green: 0.89, blue: 0.84, alpha: 1),
                NSColor(calibratedRed: 0.85, green: 0.77, blue: 0.70, alpha: 1),
            ])!
            wallpaper.draw(in: bounds, angle: -35)

            // Subtle macOS menu bar
            NSColor(calibratedWhite: 1.0, alpha: 0.68).setFill()
            NSRect(x: 0, y: size.height - 26, width: size.width, height: 26).fill()
            let menuAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor(calibratedWhite: 0.15, alpha: 1),
            ]
            NSAttributedString(string: "Teja   Ghostty   File   Edit   View   Window", attributes: menuAttrs)
                .draw(at: NSPoint(x: 16, y: size.height - 20))

            let pad: CGFloat = 14
            let gap: CGFloat = 8
            let work = NSRect(x: pad, y: pad, width: size.width - pad * 2, height: size.height - 26 - pad * 2)
            let leftW = floor((work.width - gap) / 2)
            let rightW = work.width - gap - leftW
            let topH = floor((work.height - gap) / 2)
            let bottomH = work.height - gap - topH

            let leftRect = NSRect(x: work.minX, y: work.minY, width: leftW, height: work.height)
            let topRightRect = NSRect(x: work.minX + leftW + gap, y: work.minY + bottomH + gap, width: rightW, height: topH)
            let bottomRightRect = NSRect(x: work.minX + leftW + gap, y: work.minY, width: rightW, height: bottomH)

            drawMockTile(rect: leftRect, title: "Ghostty — zsh", dark: true, bodyLines: [
                "$ teja space new",
                "Moved window to new Desktop",
                "$ luajit test.lua",
                "All checks passed ✓",
            ], highlight: true)
            drawMockTile(rect: topRightRect, title: "Teja — README.md", dark: false, bodyLines: [
                "# Teja",
                "Dynamic macOS window tiler",
                "brew install andrew-bierman/tap/teja",
            ], highlight: false)
            drawMockTile(rect: bottomRightRect, title: "Google Chrome", dark: false, bodyLines: [
                "github.com/andrew-bierman/teja",
                "CI: verify passing (macos-15)",
            ], highlight: false)

            NSColor(calibratedWhite: 0.72, alpha: 0.6).setStroke()
            let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
            border.lineWidth = 1
            border.stroke()
            return true
        }
    }

    private static func drawMockTile(rect: NSRect, title: String, dark: Bool, bodyLines: [String], highlight: Bool) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.14)
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        shadow.shadowBlurRadius = 10
        shadow.set()

        let tilePath = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
        (dark ? NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.16, alpha: 1) : NSColor.white).setFill()
        tilePath.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        tilePath.addClip()
        let headerH: CGFloat = 24
        let headerRect = NSRect(x: rect.minX, y: rect.maxY - headerH, width: rect.width, height: headerH)
        (dark ? NSColor(calibratedRed: 0.18, green: 0.19, blue: 0.22, alpha: 1) : NSColor(calibratedWhite: 0.96, alpha: 1)).setFill()
        headerRect.fill()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: dark ? NSColor(calibratedWhite: 0.85, alpha: 1) : NSColor(calibratedWhite: 0.28, alpha: 1),
        ]
        NSAttributedString(string: title, attributes: titleAttrs)
            .draw(at: NSPoint(x: rect.minX + 12, y: rect.maxY - 19))

        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: dark ? NSColor(calibratedRed: 0.78, green: 0.84, blue: 0.78, alpha: 1) : NSColor(calibratedWhite: 0.35, alpha: 1),
        ]
        for (idx, line) in bodyLines.enumerated() {
            NSAttributedString(string: line, attributes: bodyAttrs)
                .draw(at: NSPoint(x: rect.minX + 14, y: rect.maxY - headerH - 24 - CGFloat(idx) * 20))
        }
        NSGraphicsContext.restoreGraphicsState()

        if highlight {
            NSColor(calibratedRed: 0.78, green: 0.35, blue: 0.23, alpha: 0.92).setStroke()
            let stroke = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 9, yRadius: 9)
            stroke.lineWidth = 2
            stroke.stroke()
        }
    }

    private static func saveComposite(
        to url: URL,
        canvasSize: CGSize,
        left: (NSImage, CGRect),
        right: (NSImage, CGRect)
    ) {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(canvasSize.width * 2),
            pixelsHigh: Int(canvasSize.height * 2),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = canvasSize
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

        let bgRect = NSRect(origin: .zero, size: canvasSize)
        let bg = NSGradient(colors: [
            NSColor(calibratedRed: 0.97, green: 0.94, blue: 0.91, alpha: 1),
            NSColor(calibratedRed: 0.91, green: 0.86, blue: 0.81, alpha: 1),
        ])!
        bg.draw(in: bgRect, angle: -25)

        for (image, frame) in [left, right] {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.22)
            shadow.shadowOffset = NSSize(width: 0, height: -14)
            shadow.shadowBlurRadius = 32
            shadow.set()
            image.draw(in: frame)
            NSGraphicsContext.restoreGraphicsState()
        }

        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else { return }
        try? data.write(to: url)
    }
}
