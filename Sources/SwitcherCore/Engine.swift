import Foundation

/// Слова, которые пользователь набирает сам: имена, сленг, термины. Хранятся только на его компьютере.
public struct PersonalWords: Sendable, Equatable {
    public private(set) var words: Set<String> = []
    private var beginnings: [String: Int] = [:]     // начала от трёх букв → сколько слов
    public init(_ words: some Sequence<String> = []) { for w in words { insert(w) } }
    public mutating func insert(_ word: String) {
        guard words.count < 3000, words.insert(word).inserted else { return }
        for n in 3...max(3, min(word.count, 7)) { beginnings[String(word.prefix(n)), default: 0] += 1 }
    }
    func contains(_ word: String) -> Bool { words.contains(word) }
    func hasBeginning(_ letters: String) -> Bool { beginnings[letters] != nil }
}

/// На каких языках шёл текст до текущего слова.
public struct Context: Sendable, Equatable {
    var weight: [Double] = [1.0 / 3, 1.0 / 3, 1.0 / 3]
    public init() {}
    func prior(_ l: Language) -> Double { log(0.85 * weight[l.rawValue] + 0.05) }
}

public struct Candidate: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case layout          // другая раскладка
        case number          // цифры, набранные в казахской раскладке
        case kazakhLetters   // «казак» → «қазақ»
        case original        // вернуть как было
    }
    public let text: String
    public let kind: Kind
    /// Какую раскладку включить после замены. nil — не менять.
    public let switchTo: LayoutID?
}

public struct Decision: Sendable {
    /// Что сейчас на экране.
    public let typed: String
    /// Автоматическое исправление; nil — слово не трогаем.
    public let automatic: Candidate?
    /// Варианты для двойного Option по порядку. Последний возвращает исходный текст.
    public let manual: [Candidate]
    /// Насколько лучший вариант правдоподобнее набранного (ln отношения вероятностей).
    public let confidence: Double
}

public final class SwitcherEngine: Sendable {
    public struct Settings: Sendable {
        /// Порог уверенности. Выше — реже ошибаемся, но чаще молчим.
        public var threshold: Double = 2
        /// Добавка к порогу для слов из одной-двух букв.
        public var shortWord: Double = 3
        /// Насколько редко человек ошибается раскладкой: ln вероятности.
        public var layoutMistake: Double = -4.6
        /// То же для чисел в казахской раскладке: цифр в ней нет, поэтому ошибка обычная.
        public var numberMistake: Double = -1.5
        /// Штраф вариантам «казахские буквы» по сравнению со сменой раскладки.
        public var restoration: Double = -2
        /// Порог для исправления, пока слово ещё не дописано.
        public var earlyThreshold: Double = 5
        /// Начало слова считается возможным, если с него начинается хотя бы такая доля слов.
        public var possibleBeginning: Float = 1e-6
        public init() {}
    }

    private let models: [LanguageModel]
    private let layouts: [KeyboardLayout]
    private let settings: Settings

    /// Словари в исходном коде: для запуска из папки проекта. В приложении они лежат внутри .app.
    public static var bundledDictionaries: URL { URL(fileURLWithPath: "Sources/SwitcherCore/Resources") }

    /// dictionaries — папка с файлами en.txt, ru.txt, kk.txt.
    public init(dictionaries: URL, layouts: [KeyboardLayout] = [.abc, .russian, .kazakh], settings: Settings = .init()) throws {
        self.layouts = layouts
        self.settings = settings
        models = try zip(Language.allCases, ["en", "ru", "kk"]).map { lang, name in
            let file = dictionaries.appendingPathComponent(name + ".txt")
            return LanguageModel(language: lang, data: [UInt8](try Data(contentsOf: file)))
        }
    }

    // MARK: Решение

    /// keys — нажатия от пробела до пробела, layout — раскладка, в которой они сделаны.
    /// Слова из ignored пользователь просил не исправлять.
    /// wrongLayout — уже известно, что раскладка была не та: следующее слово исправлено.
    public func decide(keys: [Key], layout: LayoutID, context: Context = .init(), ignored: Set<String> = [], personal: PersonalWords = .init(), wrongLayout: Bool = false) -> Decision {
        guard let current = layouts.first(where: { $0.id == layout }), let typed = current.text(keys), !typed.isEmpty else {
            return Decision(typed: "", automatic: nil, manual: [], confidence: 0)
        }
        let now = evaluate(typed, layout, context, active: true, personal)
        var options: [(candidate: Candidate, score: Double, credible: Bool)] = []
        for other in layouts where other.id != layout {
            guard let text = other.text(keys), text != typed else { continue }
            let e = evaluate(text, other.id, context, active: false, personal)
            if let i = options.firstIndex(where: { $0.candidate.text == text }) {
                if options[i].score >= e.score { continue }
                options.remove(at: i)
            }
            let c = Candidate(text: text, kind: e.isNumber ? .number : .layout, switchTo: e.isNumber ? nil : other.id)
            options.append((c, e.score, e.credible))
        }
        options.sort { $0.score > $1.score }

        var automatic: Candidate?
        var confidence = -Double.infinity
        if let best = options.first {
            let number = best.candidate.kind == .number && layout == .kazakh
            confidence = best.score + (wrongLayout ? 0 : number ? settings.numberMistake : settings.layoutMistake) - now.score
            // «ұқ» и «өң» — слова, хотя набраны одними цифровыми клавишами.
            let (lead, core, trail) = Self.split(typed)
            let realWord = number && lead.isEmpty && !trail.contains("\"") && models[Language.kazakh.rawValue].contains(core.lowercased())
            // Двухбуквенные слова слишком легко спутать: «шт» и in, «ше» и it.
            let short = !wrongLayout && best.candidate.kind == .layout && core.count <= 2 && core.contains(where: \.isLetter)
            if confidence > settings.threshold + (short ? settings.shortWord : 0), best.credible, !realWord, Self.isSafe(typed, best.candidate, layout), !ignored.contains(typed.lowercased()) {
                automatic = best.candidate
            }
        }

        var manual = options
        for (text, score) in restore(typed, context) where text != typed {
            manual.append((Candidate(text: text, kind: .kazakhLetters, switchTo: .kazakh), score + settings.restoration, true))
        }
        // Непохожее на слово предлагаем в последнюю очередь.
        manual.sort { ($0.credible ? 1 : 0, $0.score) > ($1.credible ? 1 : 0, $1.score) }
        var list = manual.prefix(4).map(\.candidate)
        list.append(Candidate(text: typed, kind: .original, switchTo: layout))
        return Decision(typed: typed, automatic: automatic, manual: list, confidence: confidence)
    }

    /// Исправление по ходу набора, как в Punto Switcher: в текущем языке слова так не начинаются, а в другом начинаются.
    /// Сомнительные случаи ждут конца слова.
    public func decideEarly(keys: [Key], layout: LayoutID, context: Context = .init(), ignored: Set<String> = [], personal: PersonalWords = .init()) -> Candidate? {
        guard (3...7).contains(keys.count), let current = layouts.first(where: { $0.id == layout }), let typed = current.text(keys) else { return nil }
        let core = Self.split(typed).core, lower = core.lowercased()
        guard !core.isEmpty else { return nil }
        // Сокращения, числа и «10мм» оцениваются целиком.
        if core.count > 1, core.allSatisfy({ !$0.isLetter || $0.isUppercase }) { return nil }
        if core.allSatisfy({ !$0.isLetter }) || Self.isUnit(core) { return nil }
        if ignored.contains(where: { $0.hasPrefix(typed.lowercased()) }) || Self.hasLongRepeat(typed) { return nil }

        if personal.hasBeginning(lower) { return nil }
        var now = -9 - 3.0 * Double(core.count)
        for l in Language.allCases where (l == .english) == (layout == .abc) {
            let m = models[l.rawValue]
            if m.beginning(lower) >= settings.possibleBeginning { return nil }
            if let s = m.spellingOfBeginning(lower) { now = max(now, s + context.prior(l)) }
        }
        var best: (Candidate, Double)?
        for other in layouts where other.id != layout {
            guard let text = other.text(keys), text != typed else { continue }
            let word = text.lowercased()
            for l in Language.allCases where (l == .english) == (other.id == .abc) {
                let m = models[l.rawValue]
                guard m.beginning(word) >= settings.possibleBeginning || personal.hasBeginning(word), let s = m.spellingOfBeginning(word) else { continue }
                let habit = l == .kazakh && other.id == .russian || l == .russian && other.id == .kazakh ? -2.0 : 0
                let score = s + habit + context.prior(l) - Self.casePenalty(text)
                if score > (best?.1 ?? -.infinity) { best = (Candidate(text: text, kind: .layout, switchTo: other.id), score) }
            }
        }
        guard let best, best.1 + settings.layoutMistake - now > settings.earlyThreshold else { return nil }
        return best.0
    }

    /// Слово, которого нет в словарях: от 3 до 20 букв, без цифр и знаков внутри. Иначе nil.
    func unknownWord(_ text: String, layout: LayoutID) -> String? {
        let (_, core, _) = Self.split(text)
        let word = core.lowercased()
        // Смена регистра внутри слова — признак пароля или кода.
        guard (3...20).contains(word.count), core.allSatisfy(\.isLetter), !Self.hasLongRepeat(word), Self.casePenalty(core) == 0 else { return nil }
        for l in Language.allCases where (l == .english) == (layout == .abc) {
            if models[l.rawValue].contains(word) { return nil }
        }
        return word
    }

    /// Слово в казахской раскладке, которое может быть только русским. nil — по нему не понять («и», «2», «банк»).
    func isClearlyRussian(_ text: String) -> Bool? {
        let word = Self.split(text).core.lowercased()
        guard word.count >= 3, word.allSatisfy(\.isLetter) else { return nil }
        let ru = models[Language.russian.rawValue], kk = models[Language.kazakh.rawValue]
        // Есть в обоих словарях: верим, только если в русском слово намного чаще.
        if ru.contains(word), kk.contains(word) { return ru.score(word)! - kk.score(word)! > 3 ? true : nil }
        guard ru.contains(word), let r = ru.score(word) else { return false }
        // «кушти», «жумыс» — казахский, набранный без казахских букв.
        if restoreWord(Array(word), kk).contains(where: { kk.contains($0.0) }) { return false }
        return r - (kk.score(word) ?? -.infinity) > 4
    }

    /// Знаки русского слова, набранного в казахской раскладке: «Так;» → «Так,». Буквы те же.
    func russianMarks(_ keys: [Key], typed: String) -> String? {
        guard let text = layouts.first(where: { $0.id == .russian })?.text(keys), text != typed else { return nil }
        let a = Self.split(typed), b = Self.split(text)
        let cost = { (s: String) in s.reduce(0.0) { $0 + Self.markCost($1) } }
        return a.core == b.core && cost(b.lead + b.trail) - cost(a.lead + a.trail) > 2 ? text : nil
    }

    /// Перевести выделенный текст. Каждое слово разбирается отдельно, пробелы и переносы сохраняются.
    public func convert(_ text: String) -> String {
        let kazakh = Set("әіңғүұқөһӘІҢҒҮҰҚӨҺ")
        func pass(force: Bool) -> String {
            var out = "", word = "", context = Context()
            func flush() {
                guard !word.isEmpty else { return }
                let id: LayoutID = word.contains { $0.isASCII && $0.isLetter } ? .abc : word.contains(where: kazakh.contains) ? .kazakh : .russian
                let layout = layouts.first { $0.id == id }
                func fix(_ part: String) -> String? {
                    guard let layout, let keys = layout.keys(for: part) else { return nil }
                    let d = decide(keys: keys, layout: id, context: context)
                    if let a = d.automatic { return a.text }
                    if force, let m = d.manual.first, m.kind != .original { return m.text }
                    return nil
                }
                // «ghbdtn,»: запятую могли поставить уже потом, поэтому пробуем и без знаков по краям.
                let (lead, core, trail) = Self.split(word)
                if let text = fix(word) { word = text } else if core != word, let text = fix(core) { word = lead + text + trail }
                context = updated(context, with: word)
                out += word; word = ""
            }
            for ch in text { if ch.isWhitespace { flush(); out.append(ch) } else { word.append(ch) } }
            flush()
            return out
        }
        // Сначала только уверенные исправления; если их нет, пользователь всё равно просил перевести.
        let sure = pass(force: false)
        return sure != text ? sure : pass(force: true)
    }

    /// Учесть слово, которое в итоге осталось в тексте.
    public func updated(_ context: Context, with text: String) -> Context {
        let core = Self.split(text).core.lowercased()
        guard core.contains(where: \.isLetter) else { return context }
        var logs = Language.allCases.map { l in (partsScore(core, l) ?? -.infinity) + context.prior(l) }
        let m = logs.max()!
        guard m > -.infinity else { return context }
        logs = logs.map { exp($0 - m) }
        var c = context
        let sum = logs.reduce(0, +)
        for i in 0..<3 { c.weight[i] = 0.3 * context.weight[i] + 0.7 * logs[i] / sum }
        return c
    }

    // MARK: Оценка одного прочтения

    private struct Reading { var score: Double; var isNumber = false; var credible = false }

    private func evaluate(_ text: String, _ layout: LayoutID, _ context: Context, active: Bool, _ personal: PersonalWords) -> Reading {
        let (lead, core, trail) = Self.split(text)
        let marks = (lead + trail).reduce(0.0) { $0 + Self.markCost($1) } + (lead == "-" ? -2.5 : 0) + (trail.hasPrefix("-") && trail.count > 1 ? -4 : 0)
        guard !core.isEmpty else { return Reading(score: marks - 6) }
        var digits = 0, letters = 0, others = 0.0
        for ch in core { if ch.isASCII && ch.isNumber { digits += 1 } else if ch.isLetter { letters += 1 } else { others += Self.innerCost(ch) } }

        if letters == 0 {
            // Число, дата, время, телефон.
            return Reading(score: marks - 3.5 - 2.3 * Double(digits) + others, isNumber: true, credible: true)
        }
        // Артикулы, ники, сокращения: на любом языке, поэтому дороже обычного слова.
        let caps = core.allSatisfy { !$0.isLetter || $0.isUppercase }
        var score = (caps ? -7.0 : -9.0) - 3.3 * Double(letters) - 4 * Double(digits) + 1.5 * others
        if digits > 0, others == 0, Self.isUnit(core) { score = max(score, -6 - 2.3 * Double(digits) - 2 * Double(letters)) }
        var credible = false
        let lower = core.lowercased()
        for l in Language.allCases where (l == .english) == (layout == .abc) {
            guard let s = partsScore(lower, l) else { continue }
            // Для казахского слова вероятнее казахская раскладка, чем русская.
            // Для русского — русская: в казахской нет цифр и другие знаки.
            let habit = !active && (l == .kazakh && layout == .russian || l == .russian && layout == .kazakh) ? -2.0 : 0
            let total = s + habit + context.prior(l) - Self.casePenalty(core)
            if total > score { score = total; credible = isCredible(lower, l) }
        }
        // Личное слово считаем довольно частым, на каком бы языке оно ни было.
        if personal.contains(lower) { score = max(score, -8); credible = true }
        return Reading(score: score + marks, credible: credible)
    }

    /// Знаки, которые соединяют слова: «қап-қара», «екен.Киімге» без пробела после точки.
    private static func isJoint(_ c: Character) -> Bool { "-'.,!?:;/()\"".contains(c) }

    /// Слово целиком или части, соединённые знаками.
    private func partsScore(_ word: String, _ l: Language) -> Double? {
        // «әқ"ғ» — это 2015, а не два слова: части из одних цифровых клавиш словами не считаем.
        if l == .kazakh, word.contains(where: { Self.isJoint($0) && $0 != "-" }), word.allSatisfy({ Self.isJoint($0) || "әіңғүұқөһ".contains($0) }) { return nil }
        var sum = 0.0, start = word.startIndex
        func add(_ part: Substring) -> Bool {
            if part.allSatisfy(\.isNumber) {   // «1990-х», «2017-нші»
                sum += -3.5 - 2.3 * Double(part.count)
                return true
            }
            guard let s = models[l.rawValue].score(String(part)) else { return false }
            sum += s
            return true
        }
        for i in word.indices where Self.isJoint(word[i]) {
            sum -= word[i] == "-" || word[i] == "'" ? 3 : 5
            // Два знака подряд внутри слова («екен..Маған») — пустая часть.
            if i > start, !add(word[start..<i]) { return nil }
            start = word.index(after: i)
        }
        return start < word.endIndex && add(word[start...]) ? sum : nil
    }

    /// Похоже ли на слово: есть в словаре или состоит из типичных сочетаний букв.
    private func isCredible(_ word: String, _ l: Language) -> Bool {
        let m = models[l.rawValue]
        return word.split(whereSeparator: Self.isJoint).allSatisfy {
            let p = String($0)
            return m.contains(p) || p.allSatisfy(\.isNumber) || (p.count >= 4 && (m.spelling(p) ?? -.infinity) / Double(p.count + 1) > -3)
        }
    }

    // MARK: Казахские буквы

    private static let variants: [Character: [Character]] = [
        "а": ["а", "ә"], "г": ["г", "ғ"], "и": ["и", "і"], "к": ["к", "қ"], "н": ["н", "ң"],
        "о": ["о", "ө"], "у": ["у", "ү", "ұ"], "х": ["х", "һ"],
    ]

    /// Варианты с казахскими буквами, лучший первым. Части через дефис восстанавливаются отдельно.
    private func restore(_ text: String, _ context: Context) -> [(String, Double)] {
        let model = models[Language.kazakh.rawValue]
        let known = Set(LanguageModel.alphabet(.kazakh))
        var results: [(String, Double)] = [("", context.prior(.kazakh))]
        var rest = Array(text)[...]
        while let ch = rest.first {
            let isLetter = known.contains(Character(ch.lowercased()))
            let part = rest.prefix { known.contains(Character($0.lowercased())) == isLetter }
            rest = rest.dropFirst(part.count)
            if isLetter {
                let found = restoreWord(Array(part), model)
                results = results.flatMap { r in found.map { (r.0 + $0.0, r.1 + $0.1) } }.sorted { $0.1 > $1.1 }
                results = Array(results.prefix(4))
            } else {
                let cost = part.reduce(0.0) { $0 + ($1.isNumber ? -2.3 : Self.markCost($1)) }
                results = results.map { ($0.0 + String(part), $0.1 + cost) }
            }
        }
        return results
    }

    private func restoreWord(_ chars: [Character], _ model: LanguageModel) -> [(String, Double)] {
        guard chars.count <= 40 else { return [(String(chars), -200)] }
        var beam = [""]
        for ch in chars {
            let low = Character(ch.lowercased())
            var next = beam.flatMap { s in (Self.variants[low] ?? [low]).map { s + String($0) } }
            if next.count > 2048 {
                next = next.map { ($0, model.spelling($0) ?? -.infinity) }.sorted { $0.1 > $1.1 }.prefix(256).map(\.0)
            }
            beam = next
        }
        return beam.map { ($0, model.score($0) ?? -.infinity) }.sorted { $0.1 > $1.1 }.prefix(4).map { s, score in
            (String(zip(s, chars).map { $1.isUppercase ? Character($0.uppercased()) : $0 }), score)
        }
    }

    // MARK: Мелочи

    /// Случаи, где даже при высокой оценке лучше промолчать.
    private static func isSafe(_ typed: String, _ c: Candidate, _ layout: LayoutID) -> Bool {
        // «ррррррр», «керррррр». Нули — исключение: «"қққққ» это 100000.
        if hasLongRepeat(typed), !(c.kind == .number && c.text.contains("0000")) { return false }
        // Число в казахской раскладке набирают только клавишами цифрового ряда.
        if c.kind == .number, layout == .kazakh, typed.lowercased().contains(where: { $0.isLetter && !"әіңғүұқөһ".contains($0) }) { return false }
        let before = split(typed), after = split(c.text)
        // «6жас» — не «,жас»: с точки и запятой слова не начинаются.
        if after.lead.contains(where: { ",.;:".contains($0) }), before.lead.isEmpty { return false }
        // «Қалганы» — не «)алганы»: в казахской раскладке первая буква набрана намеренно.
        if layout == .kazakh, c.switchTo == .russian, !after.lead.isEmpty, before.lead.isEmpty { return false }
        // «топ1» и «1ай»: буквы те же, меняется лишь единица на кавычку. Верим, если кавычки с двух сторон
        // («1хабар1») или после неё заглавная буква («1Хабар»).
        if typed.contains(where: \.isLetter), typed.filter(\.isLetter) == c.text.filter(\.isLetter), typed.contains("1") != c.text.contains("1") {
            let quoted = typed.count > 3 && typed.first == "1" && (typed.last == "1" || typed.dropFirst().first?.isUppercase == true)
            if !quoted { return false }
        }
        return true
    }

    /// Четыре одинаковых символа подряд.
    private static func hasLongRepeat(_ s: String) -> Bool {
        var run = 0, previous: Character?
        for c in s.lowercased() {
            run = c == previous ? run + 1 : 1
            if run >= 4 { return true }
            previous = c
        }
        return false
    }

    static func split(_ text: String) -> (lead: String, core: String, trail: String) {
        let a = Array(text)
        guard let i = a.firstIndex(where: { $0.isLetter || $0.isNumber }), let j = a.lastIndex(where: { $0.isLetter || $0.isNumber }) else {
            return (text, "", "")
        }
        return (String(a[..<i]), String(a[i...j]), String(a[(j + 1)...]))
    }

    private static func markCost(_ c: Character) -> Double {
        switch c {
        case ".", ",": return -2
        case "!", "?", ":", ")", "(", "\"", "-": return -3.5
        case ";", "'", "%", "+", "/", "№", "$", "#", "@": return -6
        default: return -8
        }
    }

    /// Знаки внутри чисел, дат и адресов.
    private static func innerCost(_ c: Character) -> Double {
        switch c {
        case ".", ",", ":", "-", "/": return -2
        case "'", "@", "_": return -4
        default: return -6
        }
    }

    private static let units: Set<String> = [
        "мм", "см", "м", "км", "кг", "г", "гр", "т", "л", "мл", "га", "тг", "тнг", "руб", "млн", "млрд", "тыс", "трлн", "шт", "ч", "мин", "сек",
        "х", "й", "я", "е", "го", "ый", "ая", "ое", "му", "ти", "ми", "к", "гб", "мб", "тб", "кв", "вт", "мг", "ша", "ші",
    ]

    /// «10мм», «5G», «А4», «iPhone15»: цифры одной группой с краю.
    /// «0аржы» и «жо0» сюда не входят: это «қаржы» и «жоқ».
    private static func isUnit(_ s: String) -> Bool {
        let a = Array(s)
        if a[0].isNumber {
            let tail = a.drop(while: \.isNumber)
            return a[0] != "0" && (tail.count <= 4 && tail.allSatisfy { $0.isASCII && $0.isLetter } || units.contains(String(tail).lowercased()))
        }
        let head = a.prefix(while: \.isLetter), tail = a.dropFirst(head.count)
        return tail.allSatisfy(\.isNumber) && tail.first != "0" && (head[0].isUppercase && head.count <= 4 && head.allSatisfy(\.isUppercase) || tail.count >= 2 && head.count >= 3 && head.allSatisfy(\.isASCII))
    }

    /// Заглавная после строчной («приВет») встречается редко.
    private static func casePenalty(_ s: String) -> Double {
        var p = 0.0, previous: Character = " "
        for c in s { if c.isUppercase && previous.isLowercase { p += 4 }; previous = c }
        return min(p, 8)
    }
}
