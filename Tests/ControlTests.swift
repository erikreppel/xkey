import Foundation

@main
struct ControlTests {
    static func main() throws {
        func control(_ page: UInt32, _ usage: UInt32, wheel: Bool = false) -> InputID {
            InputID(endpoint: "0/12/1", report: 1, cookie: usage, page: page, usage: usage, direction: wheel ? 1 : 0)
        }
        func expect(_ matches: Bool, _ description: String) {
            if !matches { fatalError(description) }
        }
        var state = InputState()
        let wheel = control(1, 0x38, wheel: true)
        let button = control(9, 3)
        let command = control(7, 227)
        let key = control(7, 6)
        expect(state.receive(button, value: 1)?.input == button, "Button down")
        expect(state.receive(button, value: 1) == nil, "Held button")
        expect(state.receive(button, value: 0) == nil, "Button release")
        expect(state.receive(button, value: 1) != nil, "Next button press")
        let up = state.receive(wheel, value: 2)
        let down = state.receive(wheel, value: -1)
        expect(up?.input.name == "Wheel up" && up?.count == 2, "Signed wheel magnitude")
        expect(down?.input.name == "Wheel down" && up?.input != down?.input, "Independent directions")
        expect(state.receive(wheel, value: -1) != nil, "Consecutive equal wheel steps")
        expect(state.receive(wheel, value: 0) == nil, "Neutral wheel")
        expect(state.receive(command, value: 1) == nil, "Wait for macro chord")
        expect(state.receive(key, value: 1)?.input.modifiers == [227], "Macro chord includes Command")
        expect(state.receive(key, value: 0) == nil && state.receive(command, value: 0) == nil, "Macro release")
        expect(state.receive(command, value: 1) == nil && state.receive(command, value: 0)?.input == command, "Single modifier")
        expect(state.receive(key, value: 1)?.input.modifiers == [], "Modifiers cleared")
        let action = Shortcut(key: 6, flags: 1 << 20, label: "⌘Z")
        let profile = Profile(name: "AU05", bindings: [Mapping(input: button, name: "Undo", shortcut: action)])
        let data = try JSONEncoder().encode(["receiver": profile])
        let loaded = try JSONDecoder().decode([String: Profile].self, from: data)["receiver"]!
        expect(loaded.bindings[0].input == button && loaded.bindings[0].shortcut == action, "Persisted mapping")
        print("Control and persistence checks passed")
    }
}
