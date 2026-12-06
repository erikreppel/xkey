import AppKit
import Carbon.HIToolbox

extension Shortcut {
    static let functionKey = UInt16(kVK_Function)
    static let function = Shortcut(key: functionKey, flags: 0, label: "Fn")

    func keyboardEvents(source: CGEventSource?) -> [CGEvent] {
        let flags = CGEventFlags(rawValue: flags)
        let base = flags.subtracting(.maskSecondaryFn)
        let usesFn = key == Self.functionKey || flags.contains(.maskSecondaryFn)
        var events: [CGEvent] = []
        if usesFn {
            guard let down = Self.functionEvent(down: true, modifiers: base, source: source) else { return [] }
            events.append(down)
        }
        if key != Self.functionKey {
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return [] }
                event.flags = flags
                events.append(event)
            }
        }
        if usesFn {
            guard let up = Self.functionEvent(down: false, modifiers: base, source: source) else { return [] }
            events.append(up)
        }
        return events
    }

    static func functionEvent(down: Bool, modifiers: CGEventFlags, source: CGEventSource?) -> CGEvent? {
        let event = CGEvent(keyboardEventSource: source, virtualKey: functionKey, keyDown: down)
        event?.type = .flagsChanged
        event?.flags = down ? modifiers.union(.maskSecondaryFn) : modifiers.subtracting(.maskSecondaryFn)
        return event
    }
}

struct ShortcutRecorder {
    private var functionDown = false

    mutating func capture(_ event: NSEvent) -> Shortcut? {
        var modifiers = event.modifierFlags.intersection([.control, .option, .shift, .command])
        let label: String
        if event.type == .flagsChanged {
            guard event.keyCode == Shortcut.functionKey else { return nil }
            let wasDown = functionDown
            functionDown = event.modifierFlags.contains(.function)
            guard wasDown && !functionDown else { return nil }
            label = "Fn"
        } else {
            guard event.type == .keyDown, !event.isARepeat else { return nil }
            // Arrow and F keys can carry .function even when Fn was never pressed.
            if functionDown { modifiers.insert(.function) }
            let special: [UInt16: String] = [36:"Return", 48:"Tab", 49:"Space", 51:"Delete", 53:"Esc", 76:"Enter", 114:"Help",
                115:"Home", 116:"Page Up", 117:"⌦", 119:"End", 121:"Page Down", 123:"←", 124:"→", 125:"↓", 126:"↑"]
            if let key = special[event.keyCode] { label = key }
            else if let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first, (0xf704...0xf726).contains(scalar.value) {
                label = "F\(scalar.value - 0xf704 + 1)"
            } else {
                let text = event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
                label = text.isEmpty ? "Key \(event.keyCode)" : text
            }
        }
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.function, "Fn+"), (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return Shortcut(key: event.keyCode, flags: UInt64(modifiers.rawValue),
                        label: symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + label)
    }
}

// Several mapped buttons can hold the same modifier. Only the first press
// and the last release change its state in the receiving application.
final class FunctionHold {
    private struct Button: Hashable {
        let group: String
        let input: InputID
    }

    private var buttons: Set<Button> = []
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private let source = CGEventSource(stateID: .privateState)
    var isDown: Bool { !buttons.isEmpty }

    func press(group: String, input: InputID) -> Bool {
        if buttons.isEmpty {
            guard let down = Shortcut.functionEvent(down: true, modifiers: [], source: source),
                  startModifierTap() else { return false }
            down.post(tap: .cghidEventTap)
        }
        buttons.insert(Button(group: group, input: input))
        return true
    }

    func release(group: String, endpoint: String, cookie: UInt32? = nil) {
        keep { owner, input in
            owner != group || input.endpoint != endpoint || (cookie != nil && cookie != input.cookie)
        }
    }

    func keep(_ predicate: (String, InputID) -> Bool) {
        guard isDown else { return }
        buttons = buttons.filter { predicate($0.group, $0.input) }
        guard buttons.isEmpty else { return }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        Shortcut.functionEvent(down: false, modifiers: [], source: source)?.post(tap: .cghidEventTap)
    }

    private func startModifierTap() -> Bool {
        // Physical keyboard events carry their own flags. Add Fn while the
        // controller is held so chords with a separate keyboard reach apps.
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let hold = Unmanaged<FunctionHold>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if hold.isDown, let tap = hold.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                } else if hold.isDown {
                    event.flags.insert(.maskSecondaryFn)
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        self.tap = tap
        tapSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }
}
