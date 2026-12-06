import SwiftUI

struct Workspace: View {
    @ObservedObject var model: Model

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selected) {
                Section("Devices") {
                    ForEach(model.devices) { device in
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(device.name).fontWeight(.medium)
                                Text(device.transport ?? "Disconnected").font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "keyboard") }
                        .tag(device.id)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 205)
            .safeAreaInset(edge: .bottom) {
                Toggle("Pause mappings", isOn: Binding(get: { model.paused }, set: model.setPause))
                    .toggleStyle(.switch).controlSize(.small).padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } detail: {
            GeometryReader { pane in
                Group {
                    if let device = model.devices.first(where: { $0.id == model.selected }) {
                        deviceView(device)
                    } else {
                        ContentUnavailableView("Connect a controller", systemImage: "cable.connector",
                            description: Text("Plug in a USB receiver or connect a Bluetooth input device."))
                    }
                }
                .frame(width: pane.size.width, height: pane.size.height)
            }
        }
        .frame(minWidth: 780, minHeight: 550)
        .sheet(item: $model.draft, onDismiss: model.closeEditor) { draft in
            MappingEditor(model: model, group: draft.group)
        }
    }

    private func addMapping(_ device: DeviceRow) -> some View {
        Button { model.edit(device.id) } label: { Label("Add Mapping", systemImage: "plus") }
            .buttonStyle(.borderedProminent)
            .disabled(device.transport == nil)
    }

    private func deviceView(_ device: DeviceRow) -> some View {
        let profile = model.profile(device.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Image(systemName: "dial.low").font(.system(size: 29, weight: .medium))
                    .foregroundStyle(.teal).frame(width: 58, height: 58)
                    .background(.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 5) {
                    Text(device.name).font(.largeTitle.bold()).textSelection(.enabled)
                    HStack(spacing: 6) {
                        Circle().fill(device.transport == nil ? Color.secondary : .green).frame(width: 7, height: 7)
                        Text(device.transport.map { "Connected via \($0)" } ?? "Disconnected").foregroundStyle(.secondary)
                    }.font(.callout)
                }
                Spacer()
            }.padding(.bottom, 24)

            if !model.canListen || !model.canPost {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Allow XKey in System Settings", systemImage: "lock").font(.headline)
                    if !model.canListen { accessRow("Read controller inputs", button: "Input Monitoring", listen: true) }
                    if !model.canPost { accessRow("Send keyboard shortcuts", button: "Accessibility", listen: false) }
                    PermissionCheck(model: model)
                }
                .padding(14).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                .padding(.bottom, 18)
            }
            if let failure = model.failures[device.id] ?? model.playbackError[device.id] {
                HStack { Text(failure); Spacer(); Button("Retry") { model.refreshPermissions() } }
                    .font(.callout).padding(.bottom, 12)
            }
            HStack {
                Text("Mappings").font(.title2.bold())
                Spacer()
                if !profile.bindings.isEmpty { addMapping(device) }
            }.padding(.bottom, 12)

            if profile.bindings.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "command.square").font(.system(size: 32, weight: .light)).foregroundStyle(.secondary)
                    Text("No mappings yet").font(.headline)
                    Text("Assign a shortcut to a button or wheel turn.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    addMapping(device).padding(.top, 3)
                }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary.opacity(0.34), in: RoundedRectangle(cornerRadius: 10))
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(profile.bindings) { binding in
                            HStack(spacing: 12) {
                                Toggle("Enable \(binding.name)", isOn: Binding(get: { binding.enabled }, set: { enabled in
                                    model.update(device.id) { p in
                                        if let i = p.bindings.firstIndex(where: { $0.id == binding.id }) { p.bindings[i].enabled = enabled }
                                    }
                                })).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(binding.name).fontWeight(.medium)
                                    if binding.name != binding.input.name { Text(binding.input.name).font(.caption).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                Button(binding.shortcut.label) { model.edit(device.id, binding) }
                                    .font(.system(.body, design: .monospaced)).help("Edit mapping")
                                Menu {
                                    Button("Edit Mapping…") { model.edit(device.id, binding) }
                                    Button("Delete Mapping", role: .destructive) {
                                        model.update(device.id) { $0.bindings.removeAll { $0.id == binding.id } }
                                    }
                                } label: { Image(systemName: "ellipsis.circle") }
                                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Options for \(binding.name)")
                            }.padding(.vertical, 11).padding(.horizontal, 6)
                            Divider()
                        }
                    }
                }.frame(maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Use as a dedicated controller", isOn: Binding(get: { profile.dedicated }, set: { value in
                    model.update(device.id) { $0.dedicated = value }
                })).toggleStyle(.checkbox)
                Text(profile.dedicated
                     ? "While a mapping is active, XKey takes over this device. Unmapped controls are silent."
                     : "Controls keep their normal macOS actions and also run assigned shortcuts.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(.top, 18)
            if model.paused || model.activity[device.id] != nil {
                Divider().padding(.top, 12)
                Text(model.paused ? "Mappings paused" : "Last shortcut   \(model.activity[device.id] ?? "")")
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 8)
            }
        }.padding(24)
    }

    private func accessRow(_ text: String, button: String, listen: Bool) -> some View {
        HStack {
            Text(text).foregroundStyle(.secondary)
            Spacer()
            Button(button) { model.grant(listen) }.controlSize(.small)
        }
    }
}

private struct PermissionCheck: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button("Check permissions now") { model.recheckPermissions() }
            if model.checkedPermissions {
                Text("Input Monitoring: \(model.canListen ? "allowed" : "unavailable"). Accessibility: \(model.canPost ? "allowed" : "unavailable").")
                Text("If XKey is already enabled, remove its old entry in the affected settings pane, then add this copy.")
                Button("Show this XKey in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
            }
        }.font(.caption)
    }
}

private struct MappingEditor: View {
    @ObservedObject var model: Model
    let group: String
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Shortcut mapping").font(.title.bold())
            VStack(alignment: .leading, spacing: 8) {
                Text("Controller input").font(.headline)
                if model.learning {
                    Label("Listening to \(model.profile(group).name)…", systemImage: "waveform").fontWeight(.medium)
                    Text("Press and release the controller button, click the wheel, or turn it one step.")
                    Button("Stop listening") { model.endCapture() }
                } else {
                    if let input = model.draft?.input {
                        Label(input.name, systemImage: "checkmark.circle.fill").foregroundStyle(.teal)
                    }
                    if !model.canListen {
                        Text("Turn on XKey in Input Monitoring so it can detect your button press. Return here afterward, or reopen XKey if macOS asks.")
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Open Input Monitoring") { model.grant(true) }
                        PermissionCheck(model: model)
                    } else if model.devices.first(where: { $0.id == group })?.transport == nil {
                        Text("Reconnect the controller to learn a button.")
                    } else {
                        Button(model.draft?.input == nil ? "Listen for button" : "Change controller input") { model.learn() }
                    }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Keyboard shortcut").font(.headline)
                HStack {
                    Text(model.recording ? "Press the shortcut on your keyboard…" :
                         model.draft?.shortcut?.label ?? (model.draft?.input == nil ? "Detect a controller input first." : "Choose the shortcut this control should send."))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Use Fn") { model.chooseShortcut(.function) }
                        .disabled(model.draft?.input == nil || model.learning)
                    Button(model.recording ? "Stop" : "Record shortcut") { if model.recording { model.endCapture() } else { model.record() } }
                        .disabled(model.draft?.input == nil || model.learning)
                }
            }
            Divider()
            TextField("Mapping name", text: Binding(get: { model.draft?.name ?? "" }, set: { model.draft?.name = $0 }))
                .textFieldStyle(.roundedBorder)
            if let message = model.editorMessage {
                Label(message, systemImage: "exclamationmark.circle").foregroundStyle(.orange).font(.callout)
            }
            HStack {
                Spacer()
                Button("Cancel") { model.closeEditor() }.keyboardShortcut(.cancelAction)
                Button("Save Mapping") { model.save() }.keyboardShortcut(.defaultAction)
                    .disabled(model.draft?.shortcut == nil || model.draft?.input == nil || model.learning || model.recording)
            }
        }.padding(24).frame(width: 440)
            .onAppear { model.editorAppeared() }
    }
}
