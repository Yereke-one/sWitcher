import XCTest
@testable import SwitcherCore

final class EngineTests: XCTestCase {
    static let engine = try! SwitcherEngine(dictionaries: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/SwitcherCore/Resources"))

    /// Что появится вместо shown, набранного в раскладке layout.
    func fix(_ shown: String, _ layout: KeyboardLayout, ignored: Set<String> = []) -> String? {
        Self.engine.decide(keys: layout.keys(for: shown)!, layout: layout.id, ignored: ignored).automatic?.text
    }
    func option(_ shown: String, _ layout: KeyboardLayout) -> [String] {
        Self.engine.decide(keys: layout.keys(for: shown)!, layout: layout.id).manual.map(\.text)
    }

    func testExamplesFromSpec() {
        XCTAssertEqual(fix("0аза0", .russian), "қазақ")
        XCTAssertEqual(fix("т3л3", .russian), "тілі")
        XCTAssertEqual(fix(")аза0", .russian), "Қазақ")
        XCTAssertEqual(fix("әқәі", .kazakh), "2023")
        XCTAssertEqual(fix("ghbdtn", .abc), "привет")
        XCTAssertEqual(fix("c2ktv", .abc), "сәлем")
        XCTAssertEqual(fix("руддщ", .russian), "hello")
        XCTAssertEqual(fix("руддщ", .kazakh), "hello")
    }
    func testLeavesCorrectTextAlone() {
        for w in ["привет", "казак", "А4", "10мм", "1990-х", "2026", "18:30", "-", "он", "ол"] { XCTAssertNil(fix(w, .russian), w) }
        for w in ["ұқ", "өң", "қазақ", "сөз,", "бар", "және"] { XCTAssertNil(fix(w, .kazakh), w) }
        for w in ["hello", "3D", "iPhone15", "USD", "mail.ru", "e-mail"] { XCTAssertNil(fix(w, .abc), w) }
    }
    func testConversationalKazakh() {
        for w in ["кушти", "жаксы", "рахмет", "топ1", "1ай", "6жас", "7жыл", "ррррррррр", "керррррр"] { XCTAssertNil(fix(w, .russian), w) }
        XCTAssertEqual(fix("к8шт3", .russian), "күшті")
        XCTAssertEqual(fix("екен7Ма5ан", .russian), "екен.Маған")
        XCTAssertEqual(fix("60б000", .russian), "60,000")
        XCTAssertEqual(option("кушти", .russian).first, "күшті")
        XCTAssertEqual(option("жаксы", .russian).first, "жақсы")
    }
    func testDoubleOption() {
        XCTAssertEqual(option("казак", .russian).first, "қазақ")
        XCTAssertEqual(option("тили", .russian).first, "тілі")
        XCTAssertEqual(option("Сондай-ак", .russian).first, "Сондай-ақ")
        XCTAssertEqual(option("ghbdtn", .abc).first, "привет")
        XCTAssertEqual(option("казак", .russian).last, "казак")
        XCTAssertTrue(option("ол", .russian).contains("өл"))
    }
    func testIgnoredWordStays() { XCTAssertNil(fix("ghbdtn", .abc, ignored: ["ghbdtn"])) }
    func testNumbersInKazakhLayout() {
        for n in ["2015", "2016", "1996", "2026", "100", "35", "18:30", "11:57", "161"] {
            let typed = KeyboardLayout.kazakh.text(KeyboardLayout.russian.keys(for: n)!)!
            XCTAssertEqual(fix(typed, .kazakh), n, typed)
        }
    }
    func testNumbersKeepLayout() {
        let d = Self.engine.decide(keys: KeyboardLayout.kazakh.keys(for: "әқәі")!, layout: .kazakh)
        XCTAssertEqual(d.automatic?.kind, .number)
        XCTAssertNil(d.automatic?.switchTo)
    }
    func testCapsLockAffectsOnlyLetters() {
        let keys = [Key(code: 29, caps: true), Key(code: 18, caps: true)]
        XCTAssertEqual(KeyboardLayout.kazakh.text(keys), "Қ\"")
        XCTAssertEqual(KeyboardLayout.russian.text(keys), "01")
    }
    func testStrangeInput() {
        XCTAssertEqual(Self.engine.decide(keys: [], layout: .abc).manual.count, 0)
        XCTAssertEqual(Self.engine.decide(keys: [Key(code: 999)], layout: .abc).typed, "")
        _ = option(String(repeating: "к", count: 300), .russian)
        var seed: UInt64 = 1
        for _ in 0..<3000 {
            let keys = (0..<Int(seed >> 60)).map { _ -> Key in
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return Key(code: UInt16((seed >> 33) % 52), shift: seed >> 63 == 1, caps: (seed >> 62) & 1 == 1)
            }
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            for l in LayoutID.allCases { _ = Self.engine.decide(keys: keys, layout: l) }
        }
    }
}
