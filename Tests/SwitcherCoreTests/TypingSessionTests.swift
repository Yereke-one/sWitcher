import XCTest
@testable import SwitcherCore

/// Мини-редактор: применяет правки так же, как их увидит пользователь.
final class Editor {
    let layouts: [LayoutID: KeyboardLayout] = [.abc: .abc, .russian: .russian, .kazakh: .kazakh]
    let session = TypingSession(engine: EngineTests.engine, layouts: [.abc, .russian, .kazakh])
    var text = "", layout: LayoutID
    init(_ l: LayoutID) { layout = l; _ = session.separator(.space) }
    func apply(_ e: Edit?) {
        guard let e else { return }
        XCTAssertLessThanOrEqual(e.delete, text.count)
        text.removeLast(e.delete); text += e.insert
        if let l = e.layout { layout = l }
    }
    /// Нажимает клавиши, которые в раскладке as дали бы этот текст.
    func type(_ s: String, as l: KeyboardLayout) {
        for ch in s {
            if ch == " " { apply(session.separator(.space)); text += " "; continue }
            let k = l.keys(for: String(ch))![0]
            press(k)
        }
    }
    /// Система может переключить раскладку с опозданием: lag нажатий session видит старую.
    var lag = 0
    private var old: LayoutID?, left = 0
    func press(_ k: Key) {
        let seen = left > 0 ? old! : layout
        if left > 0 { left -= 1 }
        let e = session.key(k, layout: seen), before = layout
        apply(e)
        if e?.swallow != true { text += layouts[seen]!.text([k])! }
        if layout != before { old = before; left = lag }
    }
    func back() { session.backspace(); if !text.isEmpty { text.removeLast() } }
    func option() { apply(session.hotkey()) }
}

final class TypingSessionTests: XCTestCase {
    func testAutomaticFixSwitchesLayout() {
        let e = Editor(.russian)
        e.type("қазақ тілі ", as: .kazakh)
        XCTAssertEqual(e.text, "қазақ тілі "); XCTAssertEqual(e.layout, .kazakh)
    }
    func testThreeLanguagesInOneLine() {
        let e = Editor(.abc)
        e.type("привет ", as: .russian); e.type("қалайсың ", as: .kazakh); e.type("hello ", as: .abc)
        XCTAssertEqual(e.text, "привет қалайсың hello "); XCTAssertEqual(e.layout, .abc)
    }
    /// Порядок раскладок в системе не должен влиять на то, какая включится.
    func testRussianIsChosenInAnyLayoutOrder() throws {
        for order: [KeyboardLayout] in [[.abc, .russian, .kazakh], [.kazakh, .abc, .russian], [.kazakh, .russian, .abc]] {
            let engine = try SwitcherEngine(dictionaries: SwitcherEngine.bundledDictionaries, layouts: order)
            for word in ["привет", "спасибо", "завтра"] {
                let fix = engine.decide(keys: KeyboardLayout.russian.keys(for: word)!.map { $0 }, layout: .abc).automatic
                XCTAssertEqual(fix?.text, word); XCTAssertEqual(fix?.switchTo, .russian)
            }
        }
    }
    func testAllSixDirections() {
        let texts: [(KeyboardLayout, String)] = [(.abc, "we have a meeting tomorrow "), (.russian, "на встрече обсудим новый проект "), (.kazakh, "ол бүгін қалаға келді ")]
        for (to, text) in texts { for from in LayoutID.allCases where from != to.id {
            let e = Editor(from)
            e.type(text, as: to)
            XCTAssertEqual(e.text, text, "\(from) → \(to.id)"); XCTAssertEqual(e.layout, to.id, "\(from) → \(to.id)")
        } }
    }
    func testReturnsToShortFirstWord() {
        for text in ["на доме ", "в 2008 году ", "я и ты вместе "] {
            let e = Editor(.abc)
            e.type(text, as: .russian)
            XCTAssertEqual(e.text, text)
        }
        // Верное слово на другом языке перед исправленным не трогаем.
        let e = Editor(.abc)
        e.type("the ", as: .abc); e.type("договор ", as: .russian)
        XCTAssertEqual(e.text, "the договор ")
    }
    func testKazakhLayoutReturnedByUserStays() {
        let e = Editor(.kazakh)
        e.type("сегодня встреча ", as: .russian)
        XCTAssertEqual(e.layout, .russian)
        for _ in 0..<3 { e.layout = .kazakh; e.type("сегодня встреча ", as: .kazakh) }
        XCTAssertEqual(e.layout, .kazakh)
    }
    func testLazyKazakhKeepsLayout() {
        let e = Editor(.kazakh)
        e.type("кушти жумыс болды рахмет ", as: .kazakh)
        XCTAssertEqual(e.layout, .kazakh)
    }
    func testUndoTakenBackIsForgiven() {
        let e = Editor(.abc)
        for _ in 0..<2 { e.layout = .abc; e.type("привет ", as: .russian); e.option(); e.option() }
        XCTAssertEqual(e.text, "привет привет "); XCTAssertTrue(e.session.ignored.isEmpty); XCTAssertEqual(e.layout, .russian)
    }
    func testNumberKeepsLayout() {
        let e = Editor(.kazakh)
        e.type("2026 ", as: .russian)
        XCTAssertEqual(e.text, "2026 "); XCTAssertEqual(e.layout, .kazakh)
    }
    func testUndoIsRemembered() {
        let e = Editor(.abc)
        var saved: [String] = []
        e.session.onIgnore = { saved.append($0) }
        e.type("привет ", as: .russian); e.option()
        XCTAssertEqual(e.text, "ghbdtn "); XCTAssertEqual(e.layout, .abc); XCTAssertEqual(saved, [])
        e.type("привет ", as: .russian); e.option()
        XCTAssertEqual(e.text, "ghbdtn ghbdtn "); XCTAssertEqual(saved, ["ghbdtn"])
        e.type("привет ", as: .russian)
        XCTAssertEqual(e.text, "ghbdtn ghbdtn ghbdtn ")
    }
    func testRestoreLettersAndCycleBack() {
        let e = Editor(.russian)
        e.type("казак", as: .russian); e.option()
        XCTAssertEqual(e.text, "қазақ")
        for _ in 0..<10 where e.text != "казак" { e.option() }
        XCTAssertEqual(e.text, "казак")
        e.option(); XCTAssertEqual(e.text, "қазақ")
    }
    func testHotkeyAfterSpaceKeepsSpaces() {
        let e = Editor(.russian)
        e.type("бер казак  ", as: .russian); e.option()
        XCTAssertEqual(e.text, "бер қазақ  ")
    }
    func testChosenWordIsNotChangedAgain() {
        let e = Editor(.russian)
        e.type("казак", as: .russian); e.option(); e.option()
        let chosen = e.text
        e.apply(e.session.separator(.space)); e.text += " "
        XCTAssertEqual(e.text, chosen + " ")
    }
    func testBackspace() {
        let e = Editor(.abc)
        e.type("приветт", as: .russian); e.back(); e.type(" ", as: .russian)
        XCTAssertEqual(e.text, "привет ")
        let f = Editor(.russian)
        f.type("казак ", as: .russian); f.back(); f.option()
        XCTAssertEqual(f.text, "қазақ")
        for _ in 0..<20 { f.back() }
        f.option()
    }
    func testLayoutChangedInsideWord() {
        let e = Editor(.russian)
        e.type("т", as: .russian); e.layout = .kazakh; e.type("іл", as: .kazakh); e.layout = .russian; e.type("и ", as: .russian)
        XCTAssertEqual(e.text, "тіли ")
    }
    func testShortWordAfterClickIsLeftAlone() {
        let e = Editor(.abc)
        e.session.reset(); e.type("мен ", as: .kazakh)
        XCTAssertEqual(e.text, "vty ")
    }
    func testNothingToUndoAfterEnterOrReset() {
        let e = Editor(.abc)
        e.type("привет", as: .russian); e.apply(e.session.separator(.enter))
        XCTAssertEqual(e.text, "привет"); XCTAssertNil(e.session.hotkey())
        e.session.reset(); XCTAssertNil(e.session.hotkey())
    }
    func testScenarioCanBeDisabled() {
        let e = Editor(.abc)
        e.session.scenarios.remove(.cyrillicInEnglish); e.type("привет ", as: .russian)
        XCTAssertEqual(e.text, "ghbdtn ")
        e.option(); XCTAssertEqual(e.text, "привет ")
    }
    func testUnknownLayoutIsSkipped() {
        let e = Editor(.abc)
        XCTAssertNil(e.session.key(Key(code: 5), layout: nil)); XCTAssertNil(e.session.separator(.space)); XCTAssertNil(e.session.hotkey())
    }
    func testFixesBeforeTheWordEnds() {
        let e = Editor(.abc)
        e.type("прив", as: .russian)
        XCTAssertEqual(e.text, "прив"); XCTAssertEqual(e.layout, .russian)
        e.type("ет ", as: .russian)
        XCTAssertEqual(e.text, "привет ")
        let k = Editor(.russian)
        k.type("қаза", as: .kazakh)
        XCTAssertEqual(k.text, "қаза"); XCTAssertEqual(k.layout, .kazakh)
    }
    func testSlowLayoutSwitchLosesNothing() {
        for lag in 1...6 {
            let e = Editor(.abc); e.lag = lag
            e.type("здравствуйте қалайсыз", as: .kazakh)
            XCTAssertEqual(e.text.prefix(12), "здравствуйте", "\(lag)")
        }
    }
    func testUndoInsideTheWord() {
        let e = Editor(.abc)
        e.type("прив", as: .russian); e.option()
        XCTAssertEqual(e.text, "ghbd"); XCTAssertEqual(e.layout, .abc)
        e.type("ет ", as: .russian)
        XCTAssertEqual(e.text, "ghbdtn ")
    }
    func testEarlyFixCanBeDisabled() {
        let e = Editor(.abc); e.session.early = false
        e.type("прив", as: .russian); XCTAssertEqual(e.text, "ghbd")
        e.type("ет ", as: .russian); XCTAssertEqual(e.text, "привет ")
    }
    func testArrowStopsFixing() {
        let e = Editor(.abc)
        e.session.arrow(); e.type("привет ", as: .russian); XCTAssertEqual(e.text, "ghbdtn ")
        e.type("привет ", as: .russian); XCTAssertEqual(e.text, "ghbdtn привет ")
    }
    func testTabAndEnterCanBeExcluded() {
        let e = Editor(.abc)
        e.session.early = false; e.session.fixOnEnter = false
        e.type("привет", as: .russian); XCTAssertNil(e.session.separator(.enter))
        e.type("привет", as: .russian); XCTAssertNotNil(e.session.separator(.tab))
    }
    func testSelection() {
        let e = Editor(.abc)
        e.session.reset(); XCTAssertFalse(e.session.hasWord)
        let source = "ghbdtn, rfr ltkf?\n0аза0 т3л3"
        XCTAssertEqual(e.session.convertSelection(source)?.insert, "привет, как дела?\nқазақ тілі")
        XCTAssertEqual(e.session.hotkey()?.insert, source)
        XCTAssertEqual(e.session.hotkey()?.insert, "привет, как дела?\nқазақ тілі")
        XCTAssertEqual(EngineTests.engine.convert("казак тили"), "қазақ тілі")
    }
    func testLearnsNewWord() {
        let e = Editor(.russian)
        var saved: [String] = []
        e.session.onLearn = { saved.append($0) }
        for _ in 0..<3 { e.type("бекзатыч ", as: .russian) }
        XCTAssertEqual(saved, [])                      // третье засчитается, когда пользователь пойдёт дальше
        e.type("и ", as: .russian)
        XCTAssertEqual(saved, ["бекзатыч"])
        let k = Editor(.abc); k.session.personal = PersonalWords(["бекзатыч"])
        k.type("бекзатыч ", as: .russian)
        XCTAssertEqual(k.text, "бекзатыч ")
    }
    func testDoesNotLearnSecretsMistakesOrKnownWords() {
        let e = Editor(.abc)
        var saved: [String] = []
        e.session.onLearn = { saved.append($0) }
        for _ in 0..<5 { e.type("Qw7erTy9 hello xKqZvB ghbdtn aaaaaa ok ", as: .abc); e.layout = .abc }
        XCTAssertEqual(saved, [])
        e.session.learning = false
        for _ in 0..<5 { e.type("blorfing ", as: .abc) }
        XCTAssertEqual(saved, [])
    }
    func testCorrectedWordIsNotLearned() {
        let e = Editor(.russian)
        var saved: [String] = []
        e.session.onLearn = { saved.append($0) }
        for _ in 0..<5 { e.type("бекзатыч ", as: .russian); e.option(); e.layout = .russian }
        XCTAssertEqual(saved, [])
    }
    func testRecentFixes() {
        let e = Editor(.abc)
        e.type("привет ", as: .russian)
        XCTAssertEqual(e.session.recentFixes.map(\.typed), ["ghbdtn"]); XCTAssertEqual(e.session.recentFixes.map(\.result), ["привет"])
        e.session.reset(); XCTAssertEqual(e.session.recentFixes.count, 1)
        e.session.forgetRecentFixes(); XCTAssertEqual(e.session.recentFixes.count, 0)
    }
    func testTaps() {
        var one = TapDetector(taps: 1)
        XCTAssertFalse(one.change(isDown: true, at: 0)); XCTAssertTrue(one.change(isDown: false, at: 0.1))
        _ = one.change(isDown: true, at: 1); one.cancel(); XCTAssertFalse(one.change(isDown: false, at: 1.1))
        _ = one.change(isDown: true, at: 2); XCTAssertFalse(one.change(isDown: false, at: 3))
        var two = TapDetector(taps: 2)
        _ = two.change(isDown: true, at: 0); XCTAssertFalse(two.change(isDown: false, at: 0.1))
        _ = two.change(isDown: true, at: 0.2); XCTAssertTrue(two.change(isDown: false, at: 0.3))
    }
    /// Случайный ввод: правка никогда не стирает больше, чем набрано.
    func testRandomTypingNeverDeletesForeignText() {
        var seed: UInt64 = 7
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        let e = Editor(.russian)
        e.text = ""
        for _ in 0..<6000 {
            switch next(12) {
            case 0, 1: e.apply(e.session.separator(.space)); e.text += " "
            case 2: e.back()
            case 3: e.option()
            case 4: e.layout = LayoutID.allCases[next(3)]
            default:
                let k = Key(code: UInt16(next(48)), shift: next(6) == 0)
                guard k.code != 36, let s = e.layouts[e.layout]!.text([k]) else { continue }
                _ = s; e.press(k)
            }
        }
    }
}
