import AppKit
import SwiftUI
import SwitcherCore

/// Настройки. Хранятся только на этом Mac.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let store = UserDefaults.standard
    var onChange: () -> Void = {}

    @Published var automatic: Bool { didSet { save(automatic, "automatic") } }
    @Published var early: Bool { didSet { save(early, "early") } }
    @Published var fixOnTab: Bool { didSet { save(fixOnTab, "fixOnTab") } }
    @Published var fixOnEnter: Bool { didSet { save(fixOnEnter, "fixOnEnter") } }
    @Published var scenarios: Set<Scenario> { didSet { save(scenarios.map(\.rawValue), "scenarios") } }
    @Published var hotkey: Hotkey { didSet { save(hotkey.rawValue, "hotkey") } }
    @Published var excludedApps: [String] { didSet { save(excludedApps, "excludedApps") } }
    @Published var learning: Bool { didSet { save(learning, "learning") } }
    @Published var personalWords: [String] { didSet { save(personalWords, "personalWords") } }
    @Published var ignoredWords: [String] { didSet { save(ignoredWords, "ignoredWords") } }

    static let defaultExcluded = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable",
        "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.sublimetext.4",
        "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.jetbrains.WebStorm", "com.google.android.studio",
    ]

    private init() {
        automatic = store.object(forKey: "automatic") as? Bool ?? true
        early = store.object(forKey: "early") as? Bool ?? true
        fixOnTab = store.object(forKey: "fixOnTab") as? Bool ?? true
        fixOnEnter = store.object(forKey: "fixOnEnter") as? Bool ?? true
        // Настройки сохранены до версии 0.5: нового вида исправлений в них нет, включаем его.
        if let saved = store.stringArray(forKey: "scenarios"), !store.bool(forKey: "scenarios05") {
            store.set(saved + [Scenario.russianInKazakh.rawValue], forKey: "scenarios")
        }
        store.set(true, forKey: "scenarios05")
        scenarios = (store.stringArray(forKey: "scenarios")?.compactMap { Scenario(rawValue: $0) }).map { Set($0) } ?? Set(Scenario.allCases)
        hotkey = Hotkey(rawValue: store.string(forKey: "hotkey") ?? "") ?? .singleOption
        excludedApps = store.stringArray(forKey: "excludedApps") ?? Self.defaultExcluded
        learning = store.object(forKey: "learning") as? Bool ?? true
        personalWords = store.stringArray(forKey: "personalWords") ?? []
        ignoredWords = store.stringArray(forKey: "ignoredWords") ?? []
    }

    private func save(_ value: Any, _ key: String) {
        store.set(value, forKey: key)
        onChange()
    }
}
