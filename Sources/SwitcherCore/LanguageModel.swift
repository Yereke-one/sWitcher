import Foundation

/// Вероятность слова: частотный словарь плюс модель сочетаний букв (4-граммы) для незнакомых слов.
struct LanguageModel: Sendable {
    let language: Language
    private let index: [UInt32: Int]      // буква → номер, 0 — граница слова
    private let v: Int
    private let lexicon: [UInt64: Float]  // хеш слова → ln частоты
    private let beginnings: [UInt64: Float]  // хеш начала слова (до 6 букв) → доля таких слов в текстах
    private let n4: [Float], n3: [Float], n2: [Float], n1: [Float]
    private let s4: [Float], s3: [Float], s2: [Float], s1: Float
    private static let lexiconShare: Double = 0.95

    static func alphabet(_ l: Language) -> String {
        switch l {
        case .english: return "abcdefghijklmnopqrstuvwxyz"
        case .russian: return "абвгдеёжзийклмнопрстуфхцчшщъыьэюя"
        case .kazakh: return "аәбвгғдеёжзийкқлмнңоөпрстуұүфхһцчшщъыіьэюя"
        }
    }

    init(language: Language, data: [UInt8]) {
        self.language = language
        var idx: [UInt32: Int] = [:]
        for (i, u) in Self.alphabet(language).unicodeScalars.enumerated() { idx[u.value] = i + 1 }
        let v = idx.count + 1
        var n4 = [Float](repeating: 0, count: v * v * v * v), n3 = [Float](repeating: 0, count: v * v * v)
        var n2 = [Float](repeating: 0, count: v * v), n1 = [Float](repeating: 0, count: v)
        var s4 = n3, s3 = n2, s2 = n1, s1: Float = 0
        var starts = [UInt64: Float](minimumCapacity: 200_000)
        var words: [(UInt64, Double)] = []
        words.reserveCapacity(200_000)
        var total = 0.0, i = 0
        // Строка файла: слово, табуляция, сколько раз встретилось. Буквы занимают 1–2 байта UTF-8.
        while i < data.count {
            var hash = Self.hashSeed, codes: [Int] = [], begin: [UInt64] = []
            while i < data.count, data[i] != 9 {
                hash = Self.mix(hash, data[i])
                if data[i] < 0x80 { codes.append(idx[UInt32(data[i])] ?? 0); i += 1; begin.append(hash); continue }
                hash = Self.mix(hash, data[i + 1])
                codes.append(idx[UInt32(data[i] & 0x1F) << 6 | UInt32(data[i + 1] & 0x3F)] ?? 0)
                i += 2
                begin.append(hash)
            }
            i += 1
            var count = 0.0
            while i < data.count, data[i] != 10 { count = count * 10 + Double(data[i] - 48); i += 1 }
            i += 1
            guard !codes.isEmpty, count > 0 else { continue }
            words.append((hash, count)); total += count
            for b in begin.prefix(Self.beginningLength) { starts[b, default: 0] += Float(count) }
            let weight = Float(1 + log(count))
            var a = 0, b = 0, c = 0
            codes.append(0)
            for d in codes {
                let bc = b * v + c, abc = a * v * v + bc
                n4[abc * v + d] += weight; s4[abc] += weight
                n3[bc * v + d] += weight; s3[bc] += weight
                n2[c * v + d] += weight; s2[c] += weight
                n1[d] += weight; s1 += weight
                a = b; b = c; c = d
            }
        }
        var lex = [UInt64: Float](minimumCapacity: words.count)
        for (h, c) in words { lex[h] = Float(log(c / total)) }
        index = idx; self.v = v; lexicon = lex
        beginnings = starts.mapValues { $0 / Float(total) }
        self.n4 = n4; self.n3 = n3; self.n2 = n2; self.n1 = n1
        self.s4 = s4; self.s3 = s3; self.s2 = s2; self.s1 = s1
    }

    private static let hashSeed: UInt64 = 0xcbf2_9ce4_8422_2325
    private static func mix(_ h: UInt64, _ byte: UInt8) -> UInt64 { (h ^ UInt64(byte)) &* 0x100_0000_01b3 }
    private static func hash(_ word: String) -> UInt64 { word.utf8.reduce(hashSeed, mix) }

    func contains(_ word: String) -> Bool { lexicon[Self.hash(word)] != nil }

    static let beginningLength = 6

    /// Как часто слова языка начинаются с этих букв (учитываются первые 6).
    func beginning(_ letters: String) -> Float { beginnings[Self.hash(String(letters.prefix(Self.beginningLength)))] ?? 0 }

    /// ln P(начало слова) по сочетаниям букв, без требования, что слово закончилось.
    func spellingOfBeginning(_ letters: String) -> Double? {
        var a = 0, b = 0, c = 0, sum = 0.0
        for u in letters.unicodeScalars {
            guard let d = index[u.value] else { return nil }
            sum += step(a, b, c, d)
            a = b; b = c; c = d
        }
        return sum
    }

    /// ln P(слово) по сочетаниям букв; nil, если есть буква не из алфавита.
    func spelling(_ word: String) -> Double? {
        var a = 0, b = 0, c = 0, sum = 0.0
        for u in word.unicodeScalars {
            guard let d = index[u.value] else { return nil }
            sum += step(a, b, c, d)
            a = b; b = c; c = d
        }
        return sum + step(a, b, c, 0)
    }

    private func step(_ a: Int, _ b: Int, _ c: Int, _ d: Int) -> Double {
        let bc = b * v + c, abc = a * v * v + bc
        let p1 = (n1[d] + 1) / (s1 + Float(v))
        let p2 = (n2[c * v + d] + 5 * p1) / (s2[c] + 5)
        let p3 = (n3[bc * v + d] + 5 * p2) / (s3[bc] + 5)
        return log(Double((n4[abc * v + d] + 5 * p3) / (s4[abc] + 5)))
    }

    /// ln P(слово | язык); слово в нижнем регистре.
    func score(_ word: String) -> Double? {
        guard let sp = spelling(word) else { return nil }
        let unknown = log(1 - Self.lexiconShare) + sp
        guard let known = lexicon[Self.hash(word)] else { return unknown }
        return logAdd(log(Self.lexiconShare) + Double(known), unknown)
    }
}

func logAdd(_ a: Double, _ b: Double) -> Double {
    let m = max(a, b)
    return m == -.infinity ? m : m + log(exp(a - m) + exp(b - m))
}
