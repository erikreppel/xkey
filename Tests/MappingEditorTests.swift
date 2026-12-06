import AppKit
import IOKit.hid

@main
struct MappingEditorTests {
    static func main() {
        _ = NSApplication.shared
        let model = Model()
        let expectedListen = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        let expectedPost = CGPreflightPostEventAccess()
        model.canListen = !expectedListen
        model.canPost = !expectedPost
        model.recheckPermissions()
        precondition(model.checkedPermissions && model.canListen == expectedListen && model.canPost == expectedPost)
        let controller = "test-controller-\(UUID())"
        let button = InputID(endpoint: "2/12/1", report: 2, cookie: 17, page: 9, usage: 3, direction: 0)
        let event = InputEvent(input: button, count: 1)
        model.edit(controller)
        model.canListen = false
        model.canPost = false
        model.editorAppeared()
        model.record()
        precondition(!model.learning && !model.recording && model.draft?.input == nil)

        model.draft?.name = "Test"
        model.draft?.shortcut = Shortcut(key: 53, flags: 0, label: "Esc")
        let reopened = Model()
        precondition(reopened.draft?.id == model.draft?.id && reopened.draft?.name == "Test")
        precondition(reopened.draft?.shortcut == model.draft?.shortcut)
        reopened.canPost = false
        reopened.learning = true
        reopened.hid.received?("another-device", event)
        precondition(reopened.learning && reopened.draft?.input == nil)
        reopened.hid.received?(controller, event)
        precondition(!reopened.learning && reopened.draft?.input == button)
        reopened.save()
        let mapping = reopened.profile(controller).bindings.first
        precondition(mapping?.input == button && mapping?.name == "Test" && mapping?.shortcut.label == "Esc")
        precondition(reopened.draft == nil && Model().draft == nil)
        print("Permission gate, draft recovery, input selection, and saving passed")
    }
}
