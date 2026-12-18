import AppKit
import SwiftUI
import UniformTypeIdentifiers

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

struct SettingsView: View {
    @State private var draft: Settings
    @State private var selectedApp: String?
    @State private var showResetAlert = false

    init(initial: Settings) {
        // Each settings process opens one editing session from Hammerspoon's current settings.
        _draft = State(initialValue: initial)
        let defaultApp = initial.rules.contains(where: { $0.id == initial.focusedApp })
            ? initial.focusedApp
            : initial.rules.first?.id
        _selectedApp = State(initialValue: defaultApp)
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                layout.tabItem { Label("Layout", systemImage: "rectangle.split.2x1") }
                keyboard.tabItem { Label("Shortcuts", systemImage: "keyboard") }
                rules.tabItem { Label("Float Rules", systemImage: "line.3.horizontal.decrease") }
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
        "float": "alt+v",
        "split": "alt+s",
        "space_new": "alt+shift+n",
        "space_prev": "ctrl+alt+cmd+h",
        "space_next": "ctrl+alt+cmd+l",
        "cheatsheet": "ctrl+alt+shift+k",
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
        "float": "ctrl+alt+shift+f",
        "split": "ctrl+alt+shift+d",
        "space_new": "ctrl+alt+shift+n",
        "space_prev": "ctrl+alt+cmd+left",
        "space_next": "ctrl+alt+cmd+right",
        "cheatsheet": "ctrl+alt+shift+k",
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
    @State private var query = ""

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
        ]
        return trimmed
            .lowercased()
            .split(separator: "+")
            .map { symbols[String($0)] ?? String($0).uppercased() }
            .joined()
    }
}
