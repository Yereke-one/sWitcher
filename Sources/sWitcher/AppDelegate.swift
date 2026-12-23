import AppKit
import Carbon
import SwiftUI
import SwitcherCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let preferences = Preferences.shared
    private let inputs = InputSources()
    private var tap: KeyTap?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var reportWindow: NSWindow?
    private var timer: Timer?
    private var paused = false
    private var frontApp: NSRunningApplication?
    private var engineError: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard isInstalled() else { return }
        // Осталась запущенной прежняя версия: две копии мешали бы друг другу.
        let me = ProcessInfo.processInfo.processIdentifier
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "") where other.processIdentifier != me {
            other.terminate()
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [kTISNotifySelectedKeyboardInputSourceChanged as String, kTISNotifyEnabledKeyboardInputSourcesChanged as String] {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(layoutChanged(_:)), name: NSNotification.Name(name), object: nil)
        }
        preferences.onChange = { [weak self] in self?.applyPreferences() }
        frontApp = NSWorkspace.shared.frontmostApplication
        buildTap()
        warnAboutRivals()
        if !AXIsProcessTrusted() { showWelcome() }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        tick()
    }

    // MARK: Работа

    /// Загружает словари и связывает движок с раскладками, включёнными в системе.
    private func buildTap() {
        do {
            let inside = Bundle.main.resourceURL?.appendingPathComponent("Dictionaries")
            let folder = inside.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? SwitcherEngine.bundledDictionaries
            let engine = try SwitcherEngine(dictionaries: folder, layouts: inputs.layouts)
            let session = TypingSession(engine: engine, layouts: inputs.layouts)
            session.onIgnore = { word in
                DispatchQueue.main.async {
                    let p = Preferences.shared
                    if !p.ignoredWords.contains(word) { p.ignoredWords.append(word) }
                }
            }
            session.onForgive = { word in
                DispatchQueue.main.async { Preferences.shared.ignoredWords.removeAll { $0 == word } }
            }
            session.onLearn = { word in
                DispatchQueue.main.async {
                    let p = Preferences.shared
                    if !p.personalWords.contains(word) { p.personalWords.append(word) }
                }
            }
            let newTap = KeyTap(session: session, inputs: inputs)
            newTap.onToggleAutomatic = {
                DispatchQueue.main.async { Preferences.shared.automatic.toggle() }
            }
            tap = newTap
            engineError = nil
        } catch {
            engineError = "Не удалось загрузить словари"
        }
        applyPreferences()
    }

    private func applyPreferences() {
        guard let tap else { return updateTitle() }
        tap.session.automatic = preferences.automatic
        tap.session.early = preferences.early
        tap.session.fixOnTab = preferences.fixOnTab
        tap.session.fixOnEnter = preferences.fixOnEnter
        tap.session.scenarios = preferences.scenarios
        tap.session.learning = preferences.learning
        tap.session.personal = PersonalWords(preferences.personalWords)
        tap.session.ignored = Set(preferences.ignoredWords)
        if tap.hotkey != preferences.hotkey { tap.hotkey = preferences.hotkey }
        let id = frontApp?.bundleIdentifier ?? ""
        // Присваивание сбрасывает набранное слово, поэтому только при изменении.
        if tap.frontApp != id { tap.frontApp = id }
        let active = !paused && !preferences.excludedApps.contains(id)
        if tap.isActive != active { tap.isActive = active }
        updateTitle()
    }

    private func tick() {
        guard let tap else { return }
        if !tap.isRunning, AXIsProcessTrusted(), tap.start() {
            welcomeWindow?.close()
            updateTitle()
        }
        tap.forgetIfIdle()
    }

    @objc private func appChanged() {
        let app = NSWorkspace.shared.frontmostApplication
        if app?.processIdentifier != ProcessInfo.processInfo.processIdentifier { frontApp = app }
        applyPreferences()
    }

    @objc private func layoutChanged(_ note: Notification) {
        if note.name.rawValue == kTISNotifyEnabledKeyboardInputSourcesChanged as String {
            // Раскладки добавили или убрали: собираем таблицы заново.
            tap?.stop()
            inputs.reload()
            buildTap()
            tick()
        }
        updateTitle()
    }

    private func updateTitle() {
        let names: [LayoutID: String] = [.abc: "ENG", .russian: "РУС", .kazakh: "ҚАЗ"]
        let name = inputs.current.flatMap { names[$0] } ?? "···"
        let working = tap?.isRunning == true && tap?.isActive == true && preferences.automatic
        statusItem?.button?.title = name
        statusItem?.button?.appearsDisabled = !working
        statusItem?.button?.toolTip = working ? "sWitcher работает" : "sWitcher сейчас не исправляет автоматически"
    }

    // MARK: Меню

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let engineError { note(engineError, menu) }
        if !AXIsProcessTrusted() {
            add("Нужно разрешение «Универсальный доступ»…", #selector(askPermission), menu)
            add("Доступ включён, но не работает…", #selector(renewPermission), menu)
        }
        let names: [LayoutID: String] = [.abc: "ABC", .russian: "Русская", .kazakh: "Казахская"]
        let missing = inputs.missing.compactMap { names[$0] }
        if !missing.isEmpty { add("Добавьте раскладку: \(missing.joined(separator: ", "))…", #selector(openKeyboardSettings), menu) }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }

        let auto = add("Исправлять автоматически (⌃⌥)", #selector(toggleAutomatic), menu)
        auto.state = preferences.automatic ? .on : .off
        add(paused ? "Продолжить работу" : "Приостановить полностью", #selector(togglePause), menu)
        if let app = frontApp, let id = app.bundleIdentifier {
            let item = add("Не исправлять в «\(app.localizedName ?? id)»", #selector(toggleExcluded), menu)
            item.state = preferences.excludedApps.contains(id) ? .on : .off
        }
        note("Отменить или перевести слово: \(preferences.hotkey.title)", menu)
        menu.addItem(.separator())
        add("Сообщить об ошибке…", #selector(openReport), menu)
        add("Настройки…", #selector(openPreferences), menu)
        add("Завершить sWitcher", #selector(quit), menu)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    private func note(_ title: String, _ menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    @objc private func toggleAutomatic() { preferences.automatic.toggle() }

    @objc private func togglePause() { paused.toggle(); applyPreferences() }

    @objc private func toggleExcluded() {
        guard let id = frontApp?.bundleIdentifier else { return }
        if preferences.excludedApps.contains(id) { preferences.excludedApps.removeAll { $0 == id } } else { preferences.excludedApps.append(id) }
    }

    @objc private func askPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    /// У новой версии другая подпись, и macOS не признаёт прежнее разрешение, хотя переключатель включён.
    /// Стираем старую запись (только для sWitcher) и просим доступ заново.
    @objc private func renewPermission() {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        tool.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "kz.switcher.app"]
        tool.standardOutput = FileHandle.nullDevice
        tool.standardError = FileHandle.nullDevice
        var done = false
        do { try tool.run(); tool.waitUntilExit(); done = tool.terminationStatus == 0 } catch {}
        if !done {
            let alert = NSAlert()
            alert.messageText = "Не удалось сбросить старое разрешение"
            alert.informativeText = "В списке «Универсальный доступ» выделите sWitcher и нажмите «−». Затем нажмите «+» и выберите sWitcher в «Программах»."
            NSApplication.shared.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        askPermission()
    }

    @objc private func openKeyboardSettings() { open("x-apple.systempreferences:com.apple.Keyboard-Settings.extension") }

    private func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    @objc private func quit() { NSApplication.shared.terminate(nil) }

    // MARK: Окна

    @objc private func openPreferences() {
        if settingsWindow == nil { settingsWindow = window("Настройки sWitcher", SettingsView(preferences: preferences)) }
        show(settingsWindow)
    }

    @objc private func openReport() {
        let fixes = (tap?.session.recentFixes ?? []).reversed().map { MistakeReport(typed: $0.typed, result: $0.result) }
        reportWindow = window("Сообщить об ошибке", ReportView(recent: Array(fixes)))
        show(reportWindow)
    }

    /// Запуск прямо с установочного диска: просим сначала перенести программу.
    private func isInstalled() -> Bool {
        let path = Bundle.main.bundlePath
        guard path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") else { return true }
        let alert = NSAlert()
        alert.messageText = "Сначала установите sWitcher"
        alert.informativeText = "Перетащите значок sWitcher в папку Applications («Программы») и откройте программу оттуда."
        NSApplication.shared.activate(ignoringOtherApps: true)
        alert.runModal()
        NSApplication.shared.terminate(nil)
        return false
    }

    private func showWelcome() {
        welcomeWindow = window("sWitcher", WelcomeView(openSettings: { [weak self] in self?.askPermission() }, renew: { [weak self] in self?.renewPermission() }))
        show(welcomeWindow)
    }

    private func window<V: View>(_ title: String, _ view: V) -> NSWindow {
        let w = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.title = title
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        return w
    }

    private func show(_ w: NSWindow?) {
        NSApplication.shared.activate(ignoringOtherApps: true)
        w?.makeKeyAndOrderFront(nil)
    }

    private func warnAboutRivals() {
        let rival = NSWorkspace.shared.runningApplications.compactMap(\.localizedName)
            .first { $0.localizedCaseInsensitiveContains("Punto") || $0.localizedCaseInsensitiveContains("Caramba") }
        guard let rival else { return }
        let alert = NSAlert()
        alert.messageText = "Уже работает \(rival)"
        alert.informativeText = "Две такие программы будут исправлять друг друга. Закройте \(rival), пока пользуетесь sWitcher."
        NSApplication.shared.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
