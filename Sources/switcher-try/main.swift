// Проба движка в Терминале: введите текст так, как он выглядит в неправильной раскладке.
import SwitcherCore
import Foundation

let engine = try SwitcherEngine(dictionaries: URL(fileURLWithPath: "Sources/SwitcherCore/Resources"))
print("Введите текст, например: 0аза0 т3л3, ghbdtn, казак тили. Пустая строка — выход.")
while let line = readLine(), !line.isEmpty {
    var context = Context(), result: [String] = []
    for word in line.split(separator: " ").map(String.init) {
        // Раскладку угадываем по буквам; в приложении она будет известна точно.
        let latin = word.contains { $0.isASCII && $0.isLetter }, kazakh = word.contains { "әіңғүұқөһӘІҢҒҮҰҚӨҺ".contains($0) }
        let layout: KeyboardLayout = latin ? .abc : kazakh ? .kazakh : .russian
        guard let keys = layout.keys(for: word) else { print("  \(word): таких клавиш нет в раскладке"); result.append(word); continue }
        let d = engine.decide(keys: keys, layout: layout.id, context: context)
        let text = d.automatic?.text ?? word
        print("  \(word) → \(d.automatic?.text ?? "не трогаем")   двойной Option: \(d.manual.dropLast().map(\.text).joined(separator: ", "))")
        context = engine.updated(context, with: text)
        result.append(text)
    }
    print("Итог: \(result.joined(separator: " "))\n")
}
