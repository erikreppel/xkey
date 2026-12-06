import SwiftUI

@main
struct XKey: App {
    @StateObject private var model: Model

    init() {
        if CommandLine.arguments.contains("--list-devices") {
            let inventory = HID()
            for endpoint in inventory.endpoints.values.sorted(by: { $0.signature < $1.signature }) {
                print("\(endpoint.name)  \(endpoint.transport)  interface \(endpoint.signature)")
            }
            exit(0)
        }
        _model = StateObject(wrappedValue: Model())
    }

    var body: some Scene {
        Window("XKey", id: "workspace") {
            Workspace(model: model)
        }.defaultSize(width: 880, height: 640)
        MenuBarExtra("XKey", systemImage: "keyboard") {
            MenuControls(model: model)
        }
    }
}

private struct MenuControls: View {
    @ObservedObject var model: Model
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Open XKey") {
            openWindow(id: "workspace")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(model.paused ? "Resume Mappings" : "Pause Mappings") { model.setPause(!model.paused) }
        Divider()
        Button("Quit XKey") { NSApp.terminate(nil) }
    }
}
