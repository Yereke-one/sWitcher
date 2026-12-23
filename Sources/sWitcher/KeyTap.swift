import AppKit
import Carbon
import SwitcherCore

/// Клавиша, которая отменяет исправление или переводит слово.
enum Hotkey: String, CaseIterable {
    case singleOption, doubleOption, doubleShift, doubleControl
    var title: String {
        switch self {
        case .singleOption: return "Option"
        case .doubleOption: return "Двойной Option"
        case .doubleShift: return "Двойной Shift"
        case .doubleControl: return "Двойной Control"
        }
    }
    var taps: Int { self == .singleOption ? 1 : 2 }
    var codes: [Int64] {
        switch self {
        case .singleOption, .doubleOption: return [58, 61]
        case .doubleShift: return [56, 60]
        case .doubleControl: return [59, 62]
        }
    }
    var flag: CGEventFlags {
        switch self {
        case .singleOption, .doubleOption: return .maskAlternate
        case .doubleShift: return .maskShift
        case .doubleControl: return .maskControl
        }
    }
}

/// Перехватывает нажатия и заменяет текст. Ничего не сохраняет и не передаёт.
final class KeyTap {
    let session: TypingSession
    private let inputs: InputSources
    private var port: CFMachPort?
    private var tapDetector = TapDetector(taps: 1)
    private var toggleArmed = false     // нажаты Ctrl+Option и больше ничего
    private var lastKeyAt = 0.0
    private let eventSource = CGEventSource(stateID: .privateState)
    /// Метка собственных событий, чтобы не обрабатывать их повторно.
    private static let mark: Int64 = 0x7357_1743

    var hotkey: Hotkey = .singleOption { didSet { tapDetector = TapDetector(taps: hotkey.taps) } }
    /// Ctrl+Option: включить или выключить автоматику.
    var onToggleAutomatic: () -> Void = {}
    var isActive = true { didSet { session.reset() } }
    /// Программа, в которой сейчас печатают.
    var frontApp = "" { didSet { session.reset() } }

    init(session: TypingSession, inputs: InputSources) {
        self.session = session
        self.inputs = inputs
    }

    var isRunning: Bool { port != nil }

    func start() -> Bool {
        guard port == nil else { return true }
        let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let callback: CGEventTapCallBack = { proxy, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let swallow = Unmanaged<KeyTap>.fromOpaque(info).takeUnretainedValue().handle(proxy, type, event)
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        guard let p = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: callback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        port = p
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, p, 0), .commonModes)
        CGEvent.tapEnable(tap: p, enable: true)
        return true
    }

    func stop() {
        guard let p = port else { return }
        CGEvent.tapEnable(tap: p, enable: false)
        CFMachPortInvalidate(p)
        port = nil
    }

    /// Стереть из памяти последние слова, если давно не печатали.
    func forgetIfIdle() {
        let idle = ProcessInfo.processInfo.systemUptime - lastKeyAt
        if lastKeyAt > 0, idle > 30 { session.reset() }
        // Последние исправления живут чуть дольше: они нужны для отчёта об ошибке.
        if lastKeyAt > 0, idle > 600 { session.forgetRecentFixes(); lastKeyAt = 0 }
    }

    /// true — нажатие уже обработано, программе его не передавать.
    private func handle(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            session.reset()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        guard event.getIntegerValueField(.eventSourceUserData) != Self.mark else { return false }
        guard isActive, !IsSecureEventInputEnabled() else { session.reset(); return false }

        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        switch type {
        case .flagsChanged:
            let others: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
            let held = flags.intersection(others)
            if held == [.maskControl, .maskAlternate] {
                toggleArmed = true
            } else if held.isEmpty, toggleArmed {
                toggleArmed = false
                tapDetector.cancel()
                DispatchQueue.main.async { [self] in onToggleAutomatic() }
                return false
            } else if !held.subtracting([.maskControl, .maskAlternate]).isEmpty {
                toggleArmed = false
            }
            guard hotkey.codes.contains(code), held.subtracting(hotkey.flag).isEmpty else { tapDetector.cancel(); return false }
            if tapDetector.change(isDown: flags.contains(hotkey.flag), at: ProcessInfo.processInfo.systemUptime) {
                // Сначала программа должна увидеть, что клавиша отпущена.
                DispatchQueue.main.async { [self] in hotkeyPressed() }
            }
        case .keyDown:
            tapDetector.cancel()
            toggleArmed = false
            lastKeyAt = ProcessInfo.processInfo.systemUptime
            return keyDown(UInt16(truncatingIfNeeded: code), flags, proxy)
        default:
            tapDetector.cancel()
            toggleArmed = false
            session.reset()
        }
        return false
    }

    private func hotkeyPressed() {
        if session.hasWord {
            if let edit = session.hotkey() { perform(edit, proxy: nil) }
        } else if let field = Self.focusedField(), let text = Self.selectedText(field), let edit = session.convertSelection(text) {
            // Перенос строки, отправленный нажатием, в мессенджере отправил бы сообщение. Поэтому сначала
            // просим саму программу заменить выделение, а печатаем только однострочный текст.
            if AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, edit.insert as CFTypeRef) == .success,
               Self.selectedText(field) != text { return }
            if text.contains(where: \.isNewline) { session.reset() } else { perform(edit, proxy: nil) }
        }
    }

    private static func focusedField() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.3)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let field = value as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.3)
        return field
    }

    private static func selectedText(_ field: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field, kAXSelectedTextAttribute as CFString, &value) == .success,
              let text = value as? String, !text.isEmpty, text.count <= 5000 else { return nil }
        return text
    }

    private func keyDown(_ code: UInt16, _ flags: CGEventFlags, _ proxy: CGEventTapProxy) -> Bool {
        guard flags.intersection([.maskCommand, .maskControl]).isEmpty else { session.reset(); return false }
        let option = flags.contains(.maskAlternate)
        switch code {
        case 51:
            if option { session.reset() } else { session.backspace() }
        case 49: separate(.space, proxy)
        case 48: separate(.tab, proxy)
        case 36, 76: separate(.enter, proxy)
        case 0...50:
            // Option вводит спецсимволы, их не разбираем.
            let key = Key(code: code, shift: flags.contains(.maskShift), caps: flags.contains(.maskAlphaShift))
            if let edit = session.key(key, layout: option ? nil : inputs.current) {
                perform(edit, proxy: proxy)
                return edit.swallow
            }
        case 65, 67, 69, 75, 78, 81...92:
            _ = session.key(Key(code: code), layout: nil)   // цифровой блок
        case 123...126:
            // Со Shift это выделение текста, без него — просьба не исправлять слово.
            if flags.contains(.maskShift) { session.reset() } else { session.arrow() }
        default:
            session.reset()                                 // Esc и прочее
        }
        return false
    }

    private func separate(_ s: TypingSession.Separator, _ proxy: CGEventTapProxy) {
        if let edit = session.separator(s) { perform(edit, proxy: proxy) }
    }

    // MARK: Замена текста

    private static let browsers: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac",
        "ru.yandex.desktop.yandex-browser", "com.operasoftware.Opera", "com.brave.Browser", "company.thebrowser.Browser",
    ]

    /// proxy есть, когда правка вставляется прямо перед обрабатываемым нажатием: порядок символов не нарушится.
    private func perform(_ edit: Edit, proxy: CGEventTapProxy?) {
        var delete = edit.delete
        if delete > 0, Self.browsers.contains(frontApp) {
            // Адресная строка дописывает адрес выделенным текстом, и первый Backspace стёр бы только его.
            insert("\u{202F}", proxy)
            delete += 1
        }
        for _ in 0..<delete { press(51, proxy) }
        // В одно событие помещается до 20 единиц UTF-16.
        var rest = Substring(edit.insert)
        while !rest.isEmpty { insert(String(rest.prefix(16)), proxy); rest = rest.dropFirst(16) }
        if let layout = edit.layout { inputs.select(layout) }
    }

    private func press(_ code: CGKeyCode, _ proxy: CGEventTapProxy?) {
        for down in [true, false] { post(CGEvent(keyboardEventSource: eventSource, virtualKey: code, keyDown: down), proxy) }
    }

    private func insert(_ text: String, _ proxy: CGEventTapProxy?) {
        let units = Array(text.utf16)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: down)
            e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            post(e, proxy)
        }
    }

    private func post(_ event: CGEvent?, _ proxy: CGEventTapProxy?) {
        guard let event else { return }
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: Self.mark)
        if let proxy { event.tapPostEvent(proxy) } else { event.post(tap: .cgSessionEventTap) }
    }
}
