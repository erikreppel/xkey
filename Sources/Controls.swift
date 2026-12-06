import Foundation

struct InputID: Codable, Hashable {
    var endpoint: String
    var report: UInt32
    var cookie: UInt32
    var page: UInt32
    var usage: UInt32
    var direction: Int
    var modifiers: [UInt32] = []

    var isModifier: Bool { page == 7 && (224...231).contains(usage) }
    var name: String {
        let names = [224: "Left Control", 225: "Left Shift", 226: "Left Option", 227: "Left Command",
                     228: "Right Control", 229: "Right Shift", 230: "Right Option", 231: "Right Command"]
        let base: String
        switch (page, usage) {
        case (1, 0x38): base = direction > 0 ? "Wheel up" : "Wheel down"
        case (12, 0x238): base = direction > 0 ? "Wheel right" : "Wheel left"
        case (9, _): base = "Button \(usage)"
        case (7, 4...29): base = "Key " + String(UnicodeScalar(usage + 61)!)
        case (7, 30...39): base = "Key \((usage - 29) % 10)"
        case (7, 58...69): base = "F\(usage - 57)"
        case (7, _): base = names[Int(usage)] ?? "Keyboard \(usage)"
        case (12, 0xE9): base = "Volume up"
        case (12, 0xEA): base = "Volume down"
        case (12, 0xE2): base = "Mute"
        case (12, 0xCD): base = "Play / pause"
        default: base = String(format: "HID %04X · %04X", page, usage)
        }
        return (modifiers.compactMap { names[Int($0)] } + [base]).joined(separator: " + ")
    }
}

struct InputEvent {
    let input: InputID
    let count: Int
}

// Each interface has its own state. Keyboard modifiers emitted by a macro pad
// participate in the trigger. A modifier pressed alone fires on release.
struct InputState {
    private var held: Set<InputID> = []
    private var usedModifiers: Set<InputID> = []

    mutating func receive(_ input: InputID, value: Int) -> InputEvent? {
        let modifiers = held.filter(\.isModifier)
        if input.direction != 0 {
            guard value != 0 else { return nil }
            usedModifiers.formUnion(modifiers)
            var wheel = input
            wheel.direction = value > 0 ? 1 : -1
            wheel.modifiers = modifiers.map(\.usage).sorted()
            return InputEvent(input: wheel, count: Int(min(value.magnitude, 32)))
        }
        if value == 0 {
            guard held.remove(input) != nil else { return nil }
            if input.isModifier, usedModifiers.remove(input) == nil {
                return InputEvent(input: input, count: 1)
            }
            return nil
        }
        guard held.insert(input).inserted else { return nil }
        guard !input.isModifier else { return nil }
        usedModifiers.formUnion(modifiers)
        var chord = input
        chord.modifiers = modifiers.map(\.usage).sorted()
        return InputEvent(input: chord, count: 1)
    }
}

struct Shortcut: Codable, Equatable {
    var key: UInt16
    var flags: UInt64
    var label: String
}

struct Mapping: Identifiable, Codable {
    var id = UUID()
    var input: InputID
    var name: String
    var shortcut: Shortcut
    var enabled = true
}

struct Profile: Codable {
    var name: String
    var dedicated = true
    var bindings: [Mapping] = []
}
