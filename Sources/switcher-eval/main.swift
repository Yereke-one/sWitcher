// Автотест движка на текстах из testdata.
// Запуск: swift run -c release switcher-eval [test|dev] [порог] [-v]
import Foundation
import SwitcherCore

let args = Array(CommandLine.arguments.dropFirst())
let part = args.first(where: { ["test", "dev"].contains($0) }) ?? "test"
let verbose = args.contains("-v")
let onlySession = args.contains("session")   // только набор целиком, это быстрее
var settings = SwitcherEngine.Settings()
let numbers = args.compactMap(Double.init)
if numbers.count > 0 { settings.threshold = numbers[0] }
if numbers.count > 1 { settings.earlyThreshold = numbers[1] }
if numbers.count > 2 { settings.possibleBeginning = Float(numbers[2]) }
let clock = ContinuousClock()
let start = clock.now
let engine = try SwitcherEngine(dictionaries: URL(fileURLWithPath: "Sources/SwitcherCore/Resources"), settings: settings)
print("Набор: \(part), порог \(settings.threshold), загрузка \(clock.now - start)")

struct Sentence { let language: Language; let words: [String] }
let layouts: [Language: KeyboardLayout] = [.english: .abc, .russian: .russian, .kazakh: .kazakh]

let plain: [Character: String] = ["«": "\"", "»": "\"", "“": "\"", "”": "\"", "’": "'", "‘": "'", "–": "-", "—": "-", "…": "..."]
func clean(_ w: Substring) -> String { w.map { plain[$0] ?? String($0) }.joined() }
func load(_ name: String, _ l: Language) throws -> [Sentence] {
    String(decoding: try Data(contentsOf: URL(fileURLWithPath: "testdata/\(name)_\(part).txt")), as: UTF8.self).split(separator: "\n")
        .map { Sentence(language: l, words: $0.split(separator: " ").map(clean)) }
}
let kk = try part == "test" ? load("kk_wiki", .kazakh) + load("kk_news", .kazakh) : load("kk", .kazakh)
let ru = try load("ru", .russian), en = try load("en", .english)

struct LCG: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; return s ^ (s >> 29) }
}
var rng = LCG(s: 42)
let mixed = (kk + ru + en).shuffled(using: &rng)

func letters(_ s: String) -> Int { s.filter(\.isLetter).count }
let special = Set("әіңғүұқөһӘІҢҒҮҰҚӨҺ")
func hasKazakh(_ s: String) -> Bool { s.contains(where: special.contains) }
let folding: [Character: Character] = ["ә": "а", "і": "и", "ң": "н", "ғ": "г", "ү": "у", "ұ": "у", "қ": "к", "ө": "о", "һ": "х",
                                       "Ә": "А", "І": "И", "Ң": "Н", "Ғ": "Г", "Ү": "У", "Ұ": "У", "Қ": "К", "Ө": "О", "Һ": "Х"]
func fold(_ s: String) -> String { String(s.map { folding[$0] ?? $0 }) }
func pct(_ a: Int, _ b: Int) -> String { let x = b == 0 ? 0 : (10000 * a + b / 2) / b; return "\(x / 100).\(x % 100 < 10 ? "0" : "")\(x % 100)%" }

// 1. Правильно набранный текст: любое исправление — ошибка.
func falseFixes(_ title: String, _ text: [Sentence], _ change: (String) -> String = { $0 }, order: (Language) -> [KeyboardLayout]) {
    if onlySession { return }
    var n = 0, bad = 0, digitKeys = 0, context = Context()
    for s in text {
        for original in s.words {
            let w = change(original)
            guard let l = order(s.language).first(where: { $0.keys(for: w) != nil }), let keys = l.keys(for: w) else { continue }
            n += 1
            if let a = engine.decide(keys: keys, layout: l.id, context: context).automatic {
                bad += 1
                if w.allSatisfy({ special.contains($0) || !$0.isLetter && !$0.isNumber }), w.contains(where: special.contains) { digitKeys += 1 }
                if verbose { print("   ЛОЖНОЕ [\(s.language)] \(w) → \(a.text)") }
            }
            context = engine.updated(context, with: w)
        }
    }
    print("\(title): \(bad) на \(n) слов" + (bad > 0 ? ", 1 на \(n / bad)" : "")
          + (digitKeys > 0 ? "; без «ғғ» и подобных (одни цифровые клавиши): \(bad - digitKeys)" + (bad > digitKeys ? ", 1 на \(n / (bad - digitKeys))" : "") : ""))
}
if !args.contains("reviews") {
falseFixes("Ложные, все языки вперемешку      ", mixed) { l in l == .english ? [.abc] : l == .russian ? [.russian, .abc] : [.kazakh, .russian, .abc] }
falseFixes("Ложные, русский в казахской       ", ru.shuffled(using: &rng)) { _ in [.kazakh, .russian] }
falseFixes("Ложные, казахский без каз. букв   ", kk, fold) { _ in [.russian] }

}
// 2. Набрано не в той раскладке.
func recall(_ title: String, _ text: [Sentence], typed: (Language) -> KeyboardLayout, active: KeyboardLayout, filter: (String) -> Bool) {
    if onlySession { return }
    for neutral in [false, true] {
        var n = 0, ok = 0, wrong = 0, context = Context(), missed: [String] = []
        for s in text {
            for w in s.words {
                defer { if !neutral { context = engine.updated(context, with: w) } }
                guard filter(w), let keys = typed(s.language).keys(for: w), let shown = active.text(keys), shown != w else { continue }
                n += 1
                let a = engine.decide(keys: keys, layout: active.id, context: context).automatic
                if a?.text == w { ok += 1 } else { if a != nil { wrong += 1 }; missed.append("\(shown)→\(a?.text ?? "—") (\(w))") }
            }
        }
        print("\(title)\(neutral ? " без контекста" : "              "): \(pct(ok, n)) из \(n), исправлено неверно \(wrong)")
        if verbose { print("   ", missed.shuffled(using: &rng).prefix(25).joined(separator: "  ")) }
    }
}
func isNumber(_ w: String) -> Bool { w.contains(where: \.isNumber) && letters(w) == 0 }
let wiki = try part == "test" ? load("kk_wiki", .kazakh) : []
if !wiki.isEmpty, !args.contains("reviews") { recall("A. То же, только не новости", wiki, typed: { _ in .kazakh }, active: .russian, filter: hasKazakh) }
if !args.contains("reviews") {
recall("A. Казахский в русской    ", kk, typed: { _ in .kazakh }, active: .russian, filter: hasKazakh)
recall("B. Числа в казахской      ", mixed, typed: { _ in .russian }, active: .kazakh, filter: isNumber)
recall("C. Русский в английской   ", ru, typed: { _ in .russian }, active: .abc) { letters($0) >= 4 }
recall("C. Казахский в английской ", kk, typed: { _ in .kazakh }, active: .abc) { letters($0) >= 4 }
recall("D. Английский в русской   ", en, typed: { _ in .abc }, active: .russian) { letters($0) >= 4 }
recall("D. Английский в казахской ", en, typed: { _ in .abc }, active: .kazakh) { letters($0) >= 4 }

}
// 3. Восстановление казахских букв двойным Option.
func letterRestoration(_ title: String, _ text: [Sentence]) {
    if onlySession { return }
    var n = 0, first = 0, top3 = 0, context = Context(), missed: [String] = []
    for s in text {
        for w in s.words {
            defer { context = engine.updated(context, with: w) }
            let f = fold(w)
            guard hasKazakh(w), let keys = KeyboardLayout.russian.keys(for: f) else { continue }
            n += 1
            let m = engine.decide(keys: keys, layout: .russian, context: context).manual.map(\.text)
            if m.first == w { first += 1 } else { missed.append("\(f)→\(m.first ?? "—") (\(w))") }
            if m.prefix(3).contains(w) { top3 += 1 }
        }
    }
    print("E. Казахские буквы, \(title): первый вариант \(pct(first, n)), среди первых трёх \(pct(top3, n)) из \(n)")
    if verbose { print("   ", missed.shuffled(using: &rng).prefix(40).joined(separator: "  ")) }
}
if !wiki.isEmpty, !args.contains("reviews") { letterRestoration("не новости", wiki) }
if !args.contains("reviews") { letterRestoration("все тексты", kk) }

// 4. Скорость.
let sample = kk.prefix(400).flatMap(\.words).compactMap { KeyboardLayout.russian.keys(for: fold($0)) }
var worst = Duration.zero
let t = clock.now
for k in sample { let b = clock.now; _ = engine.decide(keys: k, layout: .russian); worst = max(worst, clock.now - b) }
print("Скорость: в среднем \((clock.now - t) / sample.count) на слово, худший случай \(worst)")


// Ключ reviews: только разговорный казахский (отзывы).
if args.contains("reviews") {
    // tune: большая настроечная часть, считаются только ложные исправления.
    let r = args.contains("tune")
        ? String(decoding: try Data(contentsOf: URL(fileURLWithPath: "testdata/kk_reviews_tune.txt")), as: UTF8.self).split(separator: "\n")
            .map { Sentence(language: .kazakh, words: $0.split(separator: " ").map(clean)) }
        : try load("kk_reviews", .kazakh)
    falseFixes("Отзывы, ложные                    ", r) { _ in [.kazakh, .russian, .abc] }
    falseFixes("Отзывы, ложные, без каз. букв     ", r, fold) { _ in [.russian] }
    if args.contains("tune") { exit(0) }
    recall("Отзывы, A. Казахский в русской   ", r, typed: { _ in .kazakh }, active: .russian, filter: hasKazakh)
    recall("Отзывы, C. Казахский в английской", r, typed: { _ in .kazakh }, active: .abc) { letters($0) >= 4 }
    letterRestoration("отзывы", r)
    exit(0)
}

// 5. Весь путь целиком: набор по клавишам с исправлением по ходу слова.
func typing(_ title: String, _ text: [Sentence], early: Bool, order: (Language) -> [KeyboardLayout], active: (Language) -> KeyboardLayout?) {
    let session = TypingSession(engine: engine, layouts: [.abc, .russian, .kazakh])
    session.early = early
    _ = session.separator(.space)
    var n = 0, wrong = 0, flicker = 0, earlyFixes = 0, letters = 0, samples: [String] = []
    for s in text {
        // Программа может вернуться к предыдущим словам, поэтому сравниваем предложение целиком.
        var shown = "", line: [(want: String, typed: String, touched: Bool)] = []
        for w in s.words {
            guard let l = order(s.language).first(where: { $0.keys(for: w) != nil }), let keys = l.keys(for: w) else { continue }
            let start = active(s.language) ?? l
            if start.id != l.id, start.text(keys) == w { continue }
            n += 1
            var touched = false
            for (i, k) in keys.enumerated() {
                let e = session.key(k, layout: start.id)
                if let e {
                    shown.removeLast(e.delete); shown += e.insert
                    if !touched { touched = true; earlyFixes += 1; letters += i + 1 }
                } else { shown += start.text([k])! }
            }
            if let e = session.separator(.space) { shown.removeLast(e.delete); shown += e.insert }
            shown += " "
            line.append((w, start.text(keys)!, touched && start.id == l.id))
        }
        _ = session.separator(.enter)
        for (got, x) in zip(shown.split(separator: " ", omittingEmptySubsequences: false), line) {
            if got != x.want { wrong += 1; samples.append("\(x.typed)→\(got) (\(x.want))") }
            else if x.touched { flicker += 1; samples.append("мигнуло: \(x.want)") }
        }
    }
    let share = active(.russian) == nil ? "" : ", по ходу слова \(pct(earlyFixes, n)), в среднем на букве \(earlyFixes == 0 ? 0 : letters / earlyFixes),\(earlyFixes == 0 ? 0 : letters * 10 / earlyFixes % 10)"
    print("\(title): неверный итог \(wrong) из \(n) (\(pct(wrong, n))), мигнуло и вернулось \(flicker)\(share)")
    if verbose { print("   ", samples.shuffled(using: &rng).prefix(30).joined(separator: "  ")) }
}
let usual: (Language) -> [KeyboardLayout] = { $0 == .english ? [.abc] : $0 == .russian ? [.russian, .abc] : [.kazakh, .russian, .abc] }
for early in [false, true] {
    print(early ? "Набор с исправлением по ходу слова" : "Набор с исправлением только после пробела")
    typing("  Правильный текст, все языки", mixed, early: early, order: usual) { _ in nil }
    typing("  Русский в казахской, верно ", ru, early: early, order: { _ in [.kazakh, .russian] }) { _ in nil }
    typing("  Русский в английской       ", ru, early: early, order: { _ in [.russian] }) { _ in .abc }
    typing("  Казахский в английской     ", kk, early: early, order: { _ in [.kazakh] }) { _ in .abc }
    typing("  Казахский в русской        ", kk, early: early, order: { _ in [.kazakh] }) { _ in .russian }
    typing("  Английский в русской       ", en, early: early, order: { _ in [.abc] }) { _ in .russian }
}
