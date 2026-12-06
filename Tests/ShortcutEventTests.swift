import AppKit

@main
struct ShortcutEventTests {
    static func main() {
        func key(_ type: NSEvent.EventType, _ code: UInt16, _ flags: NSEvent.ModifierFlags, _ text: String = "") -> NSEvent {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                             windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text,
                             isARepeat: false, keyCode: code)!
        }
        let fnDown = key(.flagsChanged, Shortcut.functionKey, .function)
        let fnUp = key(.flagsChanged, Shortcut.functionKey, [])
        var recorder = ShortcutRecorder()
        precondition(recorder.capture(fnUp) == nil)
        precondition(recorder.capture(fnDown) == nil)
        precondition(recorder.capture(fnUp) == .function)
        let tap = Shortcut.function.keyboardEvents(source: nil)
        precondition(tap.map(\.type) == [.flagsChanged, .flagsChanged])
        precondition(tap.map(\.flags) == [.maskSecondaryFn, []])
        precondition(tap.allSatisfy { $0.getIntegerValueField(.keyboardEventKeycode) == Shortcut.functionKey })

        let right = key(.keyDown, 124, [.numericPad, .function], "\u{f703}")
        let plain = recorder.capture(right)!
        precondition(plain.label == "→" && plain.flags == 0)
        precondition(plain.keyboardEvents(source: nil).map(\.type) == [.keyDown, .keyUp])

        precondition(recorder.capture(fnDown) == nil)
        let chord = recorder.capture(right)!
        precondition(chord.label == "Fn+→")
        let events = chord.keyboardEvents(source: nil)
        precondition(events.map(\.type) == [.flagsChanged, .keyDown, .keyUp, .flagsChanged])
        precondition(events.map(\.flags) == [.maskSecondaryFn, .maskSecondaryFn, .maskSecondaryFn, []])
        print("Fn recorder, Fn chords, arrows, and playback event sequences passed")
    }
}
