/// Язык текста.
public enum Language: Int, CaseIterable, Sendable { case english, russian, kazakh }

/// Раскладка, включённая в системе.
public enum LayoutID: String, CaseIterable, Sendable { case abc, russian, kazakh }

/// Одно нажатие. Код клавиши — виртуальный код macOS, он не зависит от раскладки.
public struct Key: Hashable, Sendable {
    public var code: UInt16
    public var shift: Bool
    public var caps: Bool
    public init(code: UInt16, shift: Bool = false, caps: Bool = false) {
        self.code = code; self.shift = shift; self.caps = caps
    }
}

/// Таблица «клавиша → символ». Приложение может построить её из системной раскладки.
public struct KeyboardLayout: Sendable {
    public let id: LayoutID
    let table: [UInt16: (Character, Character)]
    private let reverse: [Character: Key]

    public init(id: LayoutID, table: [UInt16: (Character, Character)]) {
        self.id = id
        self.table = table
        var r: [Character: Key] = [:]
        for code in table.keys.sorted() {
            let (base, shifted) = table[code]!
            if r[base] == nil { r[base] = Key(code: code) }
            if r[shifted] == nil { r[shifted] = Key(code: code, shift: true) }
        }
        reverse = r
    }

    /// Какой текст дают эти нажатия. nil, если клавиши нет в раскладке.
    public func text(_ keys: [Key]) -> String? {
        var s = ""
        for k in keys {
            guard let (base, shifted) = table[k.code] else { return nil }
            // Caps Lock действует только на буквы.
            let upper = base.isLetter ? k.shift != k.caps : k.shift
            s.append(upper ? shifted : base)
        }
        return s
    }

    /// Какими клавишами набрать текст. nil, если символа нет в раскладке.
    public func keys(for text: String) -> [Key]? {
        var out: [Key] = []
        for ch in text {
            guard let k = reverse[ch] else { return nil }
            out.append(k)
        }
        return out
    }
}
