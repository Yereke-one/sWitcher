import Foundation

/// Виды автоматических исправлений, которые можно отключать по отдельности.
public enum Scenario: String, CaseIterable, Sendable {
    case kazakhInRussian, numbersInKazakh, cyrillicInEnglish, englishInCyrillic, russianInKazakh
}

/// Что сделать с текстом: стереть delete символов, вставить insert, включить раскладку layout.
public struct Edit: Equatable, Sendable {
    public let delete: Int
    public let insert: String
    public let layout: LayoutID?
    /// Само нажатие не передавать программе: его символ уже есть в insert.
    public var swallow = false
}

/// Следит за набором и решает, когда исправлять. Не знает о macOS, поэтому проверяется автотестами.
/// Хранит в памяти только текущее слово и до трёх предыдущих.
public final class TypingSession {
    public enum Separator { case space, tab, enter }

    private struct Word {
        var keys: [Key]
        var layout: LayoutID        // раскладка, в которой слово начали
        var shownLayout: LayoutID   // раскладка после исправления по ходу слова
        var context: Context
        var shown: String           // что на экране
        var corrected = false       // исправлено автоматически
        var spaces = 0              // пробелов после слова
    }
    private struct Cycle { var word: Word; var options: [Candidate]; var index: Int; var undone: String? }

    private let engine: SwitcherEngine
    private let layouts: [LayoutID: KeyboardLayout]

    public var automatic = true
    /// Исправлять, не дожидаясь конца слова.
    public var early = true
    public var fixOnTab = true
    public var fixOnEnter = true
    /// После скольких отмен слово попадает в исключения.
    public var undoLimit = 2
    public var scenarios = Set(Scenario.allCases)
    /// Слова, от исправления которых пользователь отказался.
    public var ignored: Set<String> = []
    /// Запоминать незнакомые слова, которые пользователь набирает сам.
    public var learning = true
    public var personal = PersonalWords()
    /// Слово набрано достаточно раз, чтобы попасть в личный словарь.
    public var onLearn: ((String) -> Void)?
    /// Последние исправления: для отчёта об ошибке. Только в памяти.
    public private(set) var recentFixes: [(typed: String, result: String)] = []
    static let usesToLearn = 3
    static let russianToSwitch = 2
    /// Вызывается, когда список ignored пополнился.
    public var onIgnore: ((String) -> Void)?
    /// Слово убрано из ignored: пользователь передумал.
    public var onForgive: ((String) -> Void)?

    private var uses: [String: Int] = [:]       // сколько раз набрано незнакомое слово
    private var toLearn: String?                // засчитаем, если пользователь пошёл дальше
    private var undone: [String: Int] = [:]
    private var selection: (converted: String, original: String)?
    private var current: Word?
    private var last: Word?
    private var cycle: Cycle?
    private var before: [Word] = []     // неисправленные слова перед текущим: вернёмся, если раскладка была не та
    private var russianInRow = 0        // подряд явно русских слов в казахской раскладке
    private var sinceSwitch: Int?       // слов после того, как мы сами включили русскую
    private var keepKazakh = false      // пользователь вернул казахскую: не спорим
    private var skip = false            // не трогать до следующего пробела
    private var unsureStart = true      // курсор мог стоять в середине слова
    private var context = Context()

    public init(engine: SwitcherEngine, layouts: [KeyboardLayout]) {
        self.engine = engine
        self.layouts = Dictionary(layouts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Клик мышью, стрелки, смена окна, пауза: забыть всё набранное.
    public func reset() {
        current = nil; last = nil; cycle = nil; selection = nil; toLearn = nil
        skip = false; unsureStart = true
        before = []; russianInRow = 0; sinceSwitch = nil
        context = Context()
    }

    public func forgetRecentFixes() { recentFixes = [] }

    private func remember(_ typed: String, _ result: String) {
        recentFixes.append((typed, result))
        if recentFixes.count > 5 { recentFixes.removeFirst() }
    }

    /// Имена, сленг и термины. Пароли и номера сюда не попадают: слово только из букв и набрано не меньше трёх раз.
    private func learn(_ word: String) {
        guard learning, !personal.words.contains(word) else { return }
        uses[word, default: 0] += 1
        if uses[word]! >= Self.usesToLearn {
            uses[word] = nil
            personal.insert(word)
            onLearn?(word)
        } else if uses.count > 500 { uses = [:] }
    }

    /// Стрелка: курсор ушёл из слова. Как в Punto, следующее слово до пробела не исправляется.
    public func arrow() { reset(); skip = true }

    /// Есть ли слово, к которому относится горячая клавиша.
    public var hasWord: Bool { current != nil || last != nil || cycle != nil || selection != nil }

    /// Нажата клавиша с символом. Возвращает правку, если пора исправить слово.
    public func key(_ key: Key, layout: LayoutID?) -> Edit? {
        cycle = nil; selection = nil
        guard !skip else { return nil }
        guard let layout else { abandon(); return nil }
        if current == nil { current = Word(keys: [], layout: layout, shownLayout: layout, context: context, shown: "") }
        var w = current!
        // Система переключает раскладку с задержкой, поэтому после исправления годятся обе: старая и новая.
        // Любая другая значит, что пользователь переключился сам.
        guard layout == w.shownLayout || w.corrected && layout == w.layout, w.keys.count < 60,
              let text = layouts[w.shownLayout]?.text([key]) else { abandon(); return nil }
        w.keys.append(key)
        w.shown += text
        last = nil
        defer { current = w }
        // Слово уже исправлено: дописываем его сами, чтобы буквы не попали в старую раскладку.
        if w.corrected { return Edit(delete: 0, insert: text, layout: nil, swallow: true) }
        guard automatic, early, !unsureStart,
              let fix = engine.decideEarly(keys: w.keys, layout: w.layout, context: w.context, ignored: ignored, personal: personal),
              isEnabled(fix, from: w.layout), let target = fix.switchTo else { return nil }
        // Последний символ ещё не на экране.
        let edit = Edit(delete: w.shown.count - 1, insert: fix.text, layout: target, swallow: true)
        w.shown = fix.text
        w.shownLayout = target
        w.corrected = true
        return edit
    }

    private func abandon() { current = nil; last = nil; before = []; skip = true }

    public func backspace() {
        cycle = nil; selection = nil; toLearn = nil
        if current == nil { before = [] }
        guard !skip else { return }
        if var w = current {
            w.keys.removeLast(); w.shown.removeLast()
            current = w.keys.isEmpty ? nil : w
        } else if var w = last {
            last = nil
            if w.spaces > 1 { w.spaces -= 1; last = w }
            else if w.corrected { skip = true }
            else { w.spaces = 0; context = w.context; current = w }
        } else {
            unsureStart = true
        }
    }

    /// Пробел, Tab или Enter. Правку нужно выполнить до того, как разделитель попадёт в текст.
    public func separator(_ s: Separator) -> Edit? {
        cycle = nil; selection = nil
        defer { skip = false; unsureStart = false; if s != .space { last = nil; before = [] } }
        guard !skip, var w = current else {
            current = nil; before = []
            if s == .space, last != nil { last!.spaces += 1 }
            return nil
        }
        current = nil
        if let word = toLearn { learn(word); toLearn = nil }
        var edit: Edit?
        let decision = engine.decide(keys: w.keys, layout: w.shownLayout, context: w.context, ignored: ignored, personal: personal)
        let allowed = s == .space || s == .tab && fixOnTab || s == .enter && fixOnEnter
        // Проверяем и слова, исправленные по ходу: если целиком они больше похожи на исходные, вернём как было.
        if automatic, allowed, !unsureStart || w.keys.count >= 4,
           let fix = decision.automatic,
           isEnabled(fix, from: w.shownLayout) {
            edit = Edit(delete: w.shown.count, insert: fix.text, layout: fix.switchTo)
            w.shown = fix.text
            w.corrected = fix.switchTo != w.layout
        } else if !w.corrected, let word = engine.unknownWord(w.shown, layout: w.layout), decision.confidence < 0 {
            // Набрано и не исправлено, а другое прочтение не лучше: возможно, новое слово.
            toLearn = word
        }
        let after = engine.updated(w.context, with: w.shown)
        let target = edit?.layout ?? w.shownLayout
        if automatic, allowed, w.corrected, target != w.layout, let e = lookBack(w, edit, target, after) { edit = e }
        if w.corrected, let typed = layouts[w.layout]?.text(w.keys), typed != w.shown { remember(typed, w.shown) }
        context = after
        if edit == nil, automatic, allowed, let e = switchToRussian(&w) { edit = e }
        else if edit != nil { russianInRow = 0; sinceSwitch = nil }
        w.spaces = 1
        last = w
        if w.corrected || edit != nil { before = [] } else { before.append(w); if before.count > 3 { before.removeFirst() } }
        return edit
    }

    /// «Yf ljvt»: слово «Yf» слишком короткое, чтобы исправить его сразу. Когда следующее слово показало,
    /// что раскладка была не та, возвращаемся к нему.
    private func lookBack(_ w: Word, _ edit: Edit?, _ target: LayoutID, _ context: Context) -> Edit? {
        var fixed: [String] = [], delete = 0
        var passed: [String] = [], passedLength = 0     // числа одинаковы в обеих раскладках: идём дальше
        for p in before.reversed() where p.layout == w.layout {
            if !p.shown.contains(where: \.isLetter) {
                passed.insert(p.shown, at: 0)
                passedLength += p.shown.count + 1
                continue
            }
            let d = engine.decide(keys: p.keys, layout: p.layout, context: context, ignored: ignored, personal: personal, wrongLayout: true)
            guard let fix = d.automatic, isEnabled(fix, from: p.layout), w.layout == .abc || fix.switchTo == target else { break }
            fixed = [fix.text] + passed + fixed
            delete += p.shown.count + 1 + passedLength
            passed = []; passedLength = 0
        }
        guard !fixed.isEmpty else { return nil }
        // До правки на экране edit.delete символов слова, а если её нет — само слово.
        return Edit(delete: delete + (edit?.delete ?? w.shown.count), insert: fixed.joined(separator: " ") + " " + w.shown, layout: edit?.layout)
    }

    /// Русский текст в казахской раскладке: буквы те же, но цифр нет и знаки другие.
    /// После двух явно русских слов подряд включаем русскую раскладку.
    private func switchToRussian(_ w: inout Word) -> Edit? {
        if let n = sinceSwitch {
            // Одно слово могло начаться до того, как система переключилась.
            if w.layout == .kazakh, n >= 1 { keepKazakh = true; sinceSwitch = nil } else { sinceSwitch = n + 1 }
        }
        if w.layout == .russian, sinceSwitch == nil { keepKazakh = false }
        guard w.shownLayout == .kazakh, layouts[.russian] != nil else { russianInRow = 0; return nil }
        if let russian = engine.isClearlyRussian(w.shown) { russianInRow = russian ? russianInRow + 1 : 0 }
        guard russianInRow >= Self.russianToSwitch, !keepKazakh, scenarios.contains(.russianInKazakh) else { return nil }
        russianInRow = 0; sinceSwitch = 0
        guard !w.corrected, let text = engine.russianMarks(w.keys, typed: w.shown) else { return Edit(delete: 0, insert: "", layout: .russian) }
        let edit = Edit(delete: w.shown.count, insert: text, layout: .russian)
        w.shown = text
        return edit
    }

    /// Горячая клавиша при выделенном тексте. Повторное нажатие вернёт исходный.
    public func convertSelection(_ text: String) -> Edit? {
        let converted = engine.convert(text)
        guard converted != text else { return nil }
        reset()
        selection = (converted, text)
        return Edit(delete: 0, insert: converted, layout: nil)
    }

    /// Горячая клавиша: отменить исправление или предложить следующий вариант для текущего или последнего слова.
    public func hotkey() -> Edit? {
        toLearn = nil
        if let s = selection {
            selection = (s.original, s.converted)
            return Edit(delete: s.converted.count, insert: s.original, layout: nil)
        }
        if var c = cycle {
            c.index = (c.index + 1) % c.options.count
            // Прошёл по кругу и вернул исправление: это была не отмена.
            if c.options[c.index].kind != .original, let word = c.undone {
                c.undone = nil
                undone[word, default: 1] -= 1
                if ignored.remove(word) != nil { onForgive?(word) }
            }
            return apply(&c)
        }
        guard !skip, let w = current ?? last else { return nil }
        let d = engine.decide(keys: w.keys, layout: w.layout, context: w.context, personal: personal)
        var options = d.manual, undoneNow: String?
        guard let original = options.last else { return nil }
        if w.corrected {
            // Сначала отмена, затем остальные варианты.
            options = [original] + options.dropLast().filter { $0.text != w.shown } + options.dropLast().filter { $0.text == w.shown }
            let word = d.typed.lowercased()
            undoneNow = word
            undone[word, default: 0] += 1
            if undone[word]! >= undoLimit, ignored.insert(word).inserted { onIgnore?(word) }
        }
        guard options.count > 1 || options[0].text != w.shown else { return nil }
        var c = Cycle(word: w, options: options, index: 0, undone: undoneNow)
        return apply(&c)
    }

    private func apply(_ c: inout Cycle) -> Edit {
        let option = c.options[c.index]
        let spaces = String(repeating: " ", count: c.word.spaces)
        let edit = Edit(delete: c.word.shown.count + c.word.spaces, insert: option.text + spaces, layout: option.switchTo)
        c.word.shown = option.text
        context = engine.updated(c.word.context, with: option.text)
        // Слово выбрано вручную, дальше его не трогаем.
        skip = c.word.spaces == 0
        current = nil; last = nil; before = []
        cycle = c
        return edit
    }

    private func isEnabled(_ c: Candidate, from layout: LayoutID) -> Bool {
        if c.kind == .number { return scenarios.contains(.numbersInKazakh) }
        if layout == .abc { return scenarios.contains(.cyrillicInEnglish) }
        if c.switchTo == .abc { return scenarios.contains(.englishInCyrillic) }
        return scenarios.contains(.kazakhInRussian)
    }
}

/// Короткое нажатие клавиши-модификатора без других клавиш: одиночное или двойное.
public struct TapDetector {
    public let taps: Int
    private var downAt: Double?, firstTapAt: Double?
    public init(taps: Int) { self.taps = taps }

    /// Нажата или отпущена нужная клавиша. true — нажатие состоялось.
    public mutating func change(isDown: Bool, at time: Double) -> Bool {
        if isDown { downAt = time; return false }
        guard let d = downAt, time - d < 0.35 else { cancel(); return false }
        downAt = nil
        if taps == 1 { return true }
        if let first = firstTapAt, time - first < 0.55 { firstTapAt = nil; return true }
        firstTapAt = time
        return false
    }
    /// Нажато что-то ещё.
    public mutating func cancel() { downAt = nil; firstTapAt = nil }
}
