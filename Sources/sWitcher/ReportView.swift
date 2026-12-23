import AppKit
import SwiftUI

/// Одно неудачное исправление. Пользователь видит всё содержимое и сам решает, что с ним делать.
struct MistakeReport: Hashable {
    var typed = ""
    var result = ""
    var expected = ""

    var line: String { [typed, result, expected].map { $0.replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t") }

    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/sWitcher/Ошибки sWitcher.txt")

    /// Дописывает строку в список на этом Mac. Никуда не отправляет.
    func save() throws {
        let file = Self.file
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = (try? Data(contentsOf: file)) ?? Data("Набрано\tПолучилось\tНужно\n".utf8)
        data.append(Data((line + "\n").utf8))
        try data.write(to: file, options: .atomic)
    }
}

struct ReportView: View {
    let recent: [MistakeReport]
    @State private var report = MistakeReport()
    @State private var message = ""

    init(recent: [MistakeReport]) {
        self.recent = recent
        _report = State(initialValue: recent.first ?? MistakeReport())
    }

    var body: some View {
        Form {
            Section("Что пошло не так") {
                if recent.count > 1 {
                    Picker("Последние исправления", selection: $report) {
                        ForEach(recent, id: \.self) { Text("\($0.typed) → \($0.result)").tag($0) }
                    }
                }
                TextField("Набрано", text: $report.typed)
                TextField("Получилось", text: $report.result)
                TextField("Должно быть", text: $report.expected)
            }
            Section("Отчёт") {
                Text("sWitcher ничего не отправляет сам. Строка сохранится в файл на этом Mac, а вы решите, кому его передать.")
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Сохранить в список") { save() }
                    Button("Скопировать") { copy() }
                    Button("Показать файл") { NSWorkspace.shared.activateFileViewerSelecting([MistakeReport.file]) }
                }
                if !message.isEmpty { Text(message) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 380)
    }

    private func save() {
        guard !report.typed.isEmpty else { message = "Заполните поле «Набрано»."; return }
        do {
            try report.save()
            message = "Сохранено: \(report.typed)"
            report = MistakeReport()
        } catch {
            message = "Не удалось сохранить: \(error.localizedDescription)"
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("Набрано: \(report.typed)\nПолучилось: \(report.result)\nДолжно быть: \(report.expected)", forType: .string)
        message = "Скопировано."
    }
}
