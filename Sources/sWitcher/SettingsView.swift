import AppKit
import ServiceManagement
import SwiftUI
import SwitcherCore

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError = ""

    var body: some View {
        Form {
            Section("Исправление") {
                Toggle("Исправлять автоматически", isOn: $preferences.automatic)
                Toggle("Исправлять, не дожидаясь конца слова", isOn: $preferences.early).disabled(!preferences.automatic)
                Toggle("Исправлять при нажатии Tab", isOn: $preferences.fixOnTab).disabled(!preferences.automatic)
                Toggle("Исправлять при нажатии Enter", isOn: $preferences.fixOnEnter).disabled(!preferences.automatic)
                scenario(.kazakhInRussian, "Казахский в русской раскладке: 0аза0 → қазақ")
                scenario(.numbersInKazakh, "Числа в казахской раскладке: әқәі → 2023")
                scenario(.cyrillicInEnglish, "Кириллица в английской: ghbdtn → привет")
                scenario(.englishInCyrillic, "Английский в кириллице: руддщ → hello")
                scenario(.russianInKazakh, "Русский в казахской: включать русскую раскладку")
                Picker("Отменить исправление или перевести слово", selection: $preferences.hotkey) {
                    ForEach(Hotkey.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            Section("Клавиши") {
                Text("\(preferences.hotkey.title): отменить исправление, перевести последнее слово или выделенный текст, восстановить казахские буквы.")
                Text("Control + Option: включить или выключить автоматическое исправление.")
                Text("Любая стрелка: не исправлять слово, которое вы наберёте следующим.")
            }
            Section("Запуск") {
                Toggle("Открывать при входе в систему", isOn: Binding(get: { launchAtLogin }, set: { setLaunch($0) }))
                if !launchError.isEmpty { Text(launchError).foregroundStyle(.red) }
            }
            Section("Не исправлять в программах") {
                ForEach(preferences.excludedApps, id: \.self) { id in
                    HStack {
                        Text(Self.appName(id))
                        Spacer()
                        Button("Убрать") { preferences.excludedApps.removeAll { $0 == id } }
                    }
                }
                Text("Чтобы добавить программу, откройте её и выберите «Не исправлять в…» в меню sWitcher.")
                    .foregroundStyle(.secondary)
            }
            Section("Мои слова") {
                Toggle("Запоминать новые слова", isOn: $preferences.learning)
                Text("Имена, сленг и термины, которые вы набрали не меньше трёх раз. Сохраняются отдельные слова, а не текст, и только на этом Mac.")
                    .foregroundStyle(.secondary)
                ForEach(preferences.personalWords, id: \.self) { word in
                    HStack {
                        Text(word)
                        Spacer()
                        Button("Убрать") { preferences.personalWords.removeAll { $0 == word } }
                    }
                }
                if !preferences.personalWords.isEmpty {
                    Button("Забыть все слова") { preferences.personalWords = [] }
                }
            }
            Section("Слова, которые не исправляются") {
                if preferences.ignoredWords.isEmpty {
                    Text("Пока пусто. Слово попадёт сюда, если дважды отменить его исправление.").foregroundStyle(.secondary)
                } else {
                    ForEach(preferences.ignoredWords, id: \.self) { word in
                        HStack {
                            Text(word)
                            Spacer()
                            Button("Убрать") { preferences.ignoredWords.removeAll { $0 == word } }
                        }
                    }
                    Button("Очистить список") { preferences.ignoredWords = [] }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 600)
    }

    private func scenario(_ s: Scenario, _ title: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { preferences.scenarios.contains(s) },
            set: { if $0 { preferences.scenarios.insert(s) } else { preferences.scenarios.remove(s) } }
        ))
        .disabled(!preferences.automatic)
    }

    private func setLaunch(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchError = ""
        } catch {
            launchError = "Не получилось: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    static func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return url.deletingPathExtension().lastPathComponent
    }
}

/// Окно первого запуска: объясняет, зачем нужно разрешение.
struct WelcomeView: View {
    let openSettings: () -> Void
    let renew: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("sWitcher нужно одно разрешение").font(.title2).bold()
            Text("«Универсальный доступ» позволяет видеть нажатия клавиш и заменять слово, набранное не в той раскладке.")
            Text("Программа не выходит в интернет и не записывает набранный текст. Она запоминает лишь отдельные новые слова, которые вы часто используете, и только на этом Mac: это можно выключить в настройках. В полях паролей она не работает.")
            Text("Нажмите кнопку, найдите sWitcher в списке и включите переключатель. Окно закроется само.")
            Button("Открыть настройки") { openSettings() }.keyboardShortcut(.defaultAction)
            Text("Переключатель уже включён, а окно не закрывается? Так бывает после обновления: macOS помнит разрешение для прежней версии.")
                .foregroundStyle(.secondary)
            Button("Запросить доступ заново") { renew() }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 440)
    }
}
