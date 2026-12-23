import AppKit
import Carbon
import SwitcherCore

/// Раскладки, включённые в системе.
final class InputSources {
    private var sources: [LayoutID: TISInputSource] = [:]
    private var idByName: [String: LayoutID] = [:]
    private(set) var layouts: [KeyboardLayout] = []

    init() { reload() }

    func reload() {
        sources = [:]; idByName = [:]; layouts = []
        guard let list = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] else { return }
        for source in list {
            guard let name = Self.name(source), let id = Self.layoutID(source), let table = Self.table(source) else { continue }
            idByName[name] = id
            if sources[id] == nil {
                sources[id] = source
                layouts.append(KeyboardLayout(id: id, table: table))
            }
        }
    }

    var missing: [LayoutID] { LayoutID.allCases.filter { sources[$0] == nil } }

    /// Включённая сейчас раскладка; nil, если это другой язык.
    var current: LayoutID? {
        guard let s = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(), let name = Self.name(s) else { return nil }
        return idByName[name]
    }

    func select(_ id: LayoutID) {
        guard let s = sources[id], current != id else { return }
        TISSelectInputSource(s)
    }

    private static func name(_ s: TISInputSource) -> String? {
        guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
    }

    private static func layoutID(_ s: TISInputSource) -> LayoutID? {
        guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceLanguages),
              let languages = Unmanaged<CFArray>.fromOpaque(p).takeUnretainedValue() as? [String],
              let first = languages.first else { return nil }
        switch first.prefix(2) {
        case "en": return .abc
        case "ru": return .russian
        case "kk": return .kazakh
        default: return nil
        }
    }

    /// Читает из системы, какой символ стоит на каждой клавише.
    private static func table(_ s: TISInputSource) -> [UInt16: (Character, Character)]? {
        guard let p = TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        var table: [UInt16: (Character, Character)] = [:]
        data.withUnsafeBytes { raw in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return }
            func symbol(_ code: UInt16, _ modifiers: UInt32) -> Character? {
                var dead: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), modifiers, UInt32(LMGetKbdType()),
                                            OptionBits(1 << kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
                guard status == 0, length > 0 else { return nil }
                let text = String(decoding: chars.prefix(length), as: UTF16.self)
                guard text.count == 1, let c = text.first, let u = text.unicodeScalars.first, u.value > 32, u.value != 127 else { return nil }
                return c
            }
            // 0–50 — буквенно-цифровая часть; 36, 48, 49 — Enter, Tab и пробел.
            for code in UInt16(0)...50 where ![36, 48, 49].contains(code) {
                if let base = symbol(code, 0), let shifted = symbol(code, 2) { table[code] = (base, shifted) }
            }
        }
        return table.isEmpty ? nil : table
    }
}
