import AppKit
import SwiftUI
import IOKit.hid

struct DeviceRow: Identifiable {
    var id: String
    var name: String
    var transport: String?
}

struct Draft: Identifiable, Codable {
    let id: UUID
    let group: String
    var input: InputID?
    var name: String
    var shortcut: Shortcut?
}

final class Model: ObservableObject {
    let hid = HID()
    private let heldFn = FunctionHold()
    @Published var playbackError: [String: String] = [:]
    @Published var profiles: [String: Profile]
    @Published var devices: [DeviceRow] = []
    @Published var selected: String?
    @Published var paused: Bool
    @Published var canListen = false
    @Published var canPost = false
    @Published var checkedPermissions = false
    @Published var failures: [String: String] = [:]
    @Published var draft: Draft? {
        didSet {
            if let draft, let data = try? JSONEncoder().encode(draft) {
                defaults.set(data, forKey: Self.draftKey)
            } else {
                defaults.removeObject(forKey: Self.draftKey)
            }
        }
    }
    @Published var learning = false
    @Published var recording = false
    @Published var activity: [String: String] = [:]
    @Published var editorMessage: String?
    private var timeout: Timer?
    private var monitor: Any?
    private let defaults = UserDefaults.standard
    private var pendingLearn = false
    private static let draftKey = "MappingDraft.v1"
    private static let profilesKey = "DeviceProfiles.v1"

    init() {
        profiles = defaults.data(forKey: Self.profilesKey).flatMap {
            try? JSONDecoder().decode([String: Profile].self, from: $0)
        } ?? [:]
        paused = defaults.bool(forKey: "Paused")
        draft = defaults.data(forKey: Self.draftKey).flatMap { try? JSONDecoder().decode(Draft.self, from: $0) }
        selected = draft?.group
        hid.changed = { [weak self] in self?.refreshDevices() }
        hid.received = { [weak self] group, event in self?.receive(group, event) }
        hid.released = { [weak self] group, input in
            self?.heldFn.release(group: group, endpoint: input.endpoint, cookie: input.cookie)
        }
        hid.closed = { [weak self] endpoint in
            self?.heldFn.release(group: endpoint.group, endpoint: endpoint.signature)
        }
        hid.modifierPressed = { [weak self] group, input in
            guard let self, let mapping = self.activeMapping(group, input), mapping.shortcut == .function else { return }
            self.holdFunction(group, mapping)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.heldFn.keep { _, _ in false }
        }
        refreshDevices()
        refreshPermissions()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshPermissions()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.endCapture()
        }
        let permissionTimer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refreshPermissions(force: false) }
        RunLoop.main.add(permissionTimer, forMode: .common)
    }

    func refreshPermissions(force: Bool = true) {
        let listen = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        let post = CGPreflightPostEventAccess()
        guard force || listen != canListen || post != canPost else { return }
        canListen = listen
        canPost = post
        if learning && !listen { endCapture() }
        configure()
        startPendingLearn()
    }

    func recheckPermissions() {
        refreshPermissions()
        checkedPermissions = true
    }

    func grant(_ listen: Bool) {
        if listen { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
        else { _ = CGRequestPostEventAccess() }
        let pane = listen ? "Privacy_ListenEvent" : "Privacy_Accessibility"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
        refreshPermissions()
    }

    private func refreshDevices() {
        var rows = profiles.mapValues { DeviceRow(id: "", name: $0.name, transport: nil) }
        for device in hid.endpoints.values { rows[device.group] = DeviceRow(id: device.group, name: device.name, transport: device.transport) }
        devices = rows.map { DeviceRow(id: $0.key, name: $0.value.name, transport: $0.value.transport) }.sorted {
            if ($0.transport != nil) != ($1.transport != nil) { return $0.transport != nil }
            return ($0.name, $0.id) < ($1.name, $1.id)
        }
        if !devices.contains(where: { $0.id == selected }) { selected = devices.first?.id }
        if learning, devices.first(where: { $0.id == draft?.group })?.transport == nil {
            endCapture()
            editorMessage = "The device disconnected. Reconnect it to learn an input."
        }
        configure()
        startPendingLearn()
    }

    func profile(_ group: String) -> Profile {
        profiles[group] ?? Profile(name: devices.first(where: { $0.id == group })?.name ?? "External controller")
    }

    func update(_ group: String, _ edit: (inout Profile) -> Void) {
        var value = profile(group)
        edit(&value)
        profiles[group] = value
        if let data = try? JSONEncoder().encode(profiles) { defaults.set(data, forKey: Self.profilesKey) }
        configure()
    }

    func setPause(_ value: Bool) {
        paused = value
        defaults.set(value, forKey: "Paused")
        endCapture()
    }

    private func configure() {
        var groups: [String: Bool] = [:]
        if canListen {
            for device in devices where device.transport != nil {
                if learning, draft?.group == device.id { groups[device.id] = true }
                else if !paused, canPost, draft == nil, let profile = profiles[device.id],
                        profile.bindings.contains(where: \.enabled) { groups[device.id] = profile.dedicated }
            }
        }
        heldFn.keep { group, input in groups[group] != nil && activeMapping(group, input)?.shortcut == .function }
        failures = hid.configure(groups: groups)
    }

    func edit(_ group: String, _ binding: Mapping? = nil) {
        editorMessage = nil
        draft = Draft(id: binding?.id ?? UUID(), group: group, input: binding?.input,
                      name: binding?.name ?? "", shortcut: binding?.shortcut)
        configure()
    }

    func editorAppeared() {
        pendingLearn = draft?.input == nil
        startPendingLearn()
    }

    private func startPendingLearn() {
        guard pendingLearn, NSApp.isActive, canListen, let group = draft?.group,
              devices.contains(where: { $0.id == group && $0.transport != nil }) else { return }
        learn()
    }

    func learn() {
        guard let group = draft?.group, canListen else { return }
        pendingLearn = false
        endCapture()
        editorMessage = nil
        learning = true
        configure()
        if let failure = failures[group] {
            endCapture()
            editorMessage = failure
            return
        }
        timeout = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
            self?.endCapture()
            self?.editorMessage = "No input received. Try again with a button press or a single wheel step."
        }
    }

    func endCapture() {
        timeout?.invalidate()
        timeout = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        learning = false
        recording = false
        configure()
    }

    func closeEditor() {
        pendingLearn = false
        draft = nil
        endCapture()
    }

    func save() {
        guard let draft, let input = draft.input, let shortcut = draft.shortcut else { return }
        let profile = profile(draft.group)
        guard !profile.bindings.contains(where: { $0.id != draft.id && $0.input == input }) else {
            editorMessage = "This input already has a mapping. Edit its existing shortcut."
            return
        }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var binding = Mapping(id: draft.id, input: input, name: name.isEmpty ? input.name : name, shortcut: shortcut)
        update(draft.group) { profile in
            if let index = profile.bindings.firstIndex(where: { $0.id == draft.id }) {
                binding.enabled = profile.bindings[index].enabled
                profile.bindings[index] = binding
            } else { profile.bindings.append(binding) }
        }
        closeEditor()
    }

    private func receive(_ group: String, _ event: InputEvent) {
        if learning, draft?.group == group {
            let oldName = draft?.input?.name
            if draft?.name.isEmpty == true || draft?.name == oldName { draft?.name = event.input.name }
            draft?.input = event.input
            learning = false
            timeout?.invalidate()
            // Let IOKit finish delivering this report before closing its session.
            DispatchQueue.main.async { [weak self] in self?.configure() }
            return
        }
        guard let binding = activeMapping(group, event.input) else { return }
        if binding.shortcut == .function && event.input.direction == 0 {
            // Modifier inputs already started their hold on the physical down edge.
            if !event.input.isModifier { holdFunction(group, binding) }
            return
        }
        for _ in 0..<event.count { send(binding.shortcut) }
        activity[group] = "\(binding.name)   →   \(binding.shortcut.label)"
    }

    private func activeMapping(_ group: String, _ input: InputID) -> Mapping? {
        guard draft == nil, !paused, canListen, canPost else { return nil }
        return profiles[group]?.bindings.first { $0.enabled && $0.input == input }
    }

    private func holdFunction(_ group: String, _ binding: Mapping) {
        if heldFn.press(group: group, input: binding.input) {
            playbackError[group] = nil
            activity[group] = "\(binding.name)   →   Fn"
        } else {
            playbackError[group] = "macOS couldn’t activate the Fn modifier. Check Input Monitoring and Accessibility, then reopen XKey."
        }
    }

    func record() {
        guard draft?.input != nil else { return }
        endCapture()
        editorMessage = nil
        recording = true
        var recorder = ShortcutRecorder()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, self.recording else { return event }
            if let shortcut = recorder.capture(event) {
                self.chooseShortcut(shortcut)
                return nil
            }
            return event.type == .flagsChanged && event.keyCode == Shortcut.functionKey ? nil : event
        }
    }

    func chooseShortcut(_ shortcut: Shortcut) {
        guard draft?.input != nil else { return }
        draft?.shortcut = shortcut
        endCapture()
    }

    private func send(_ shortcut: Shortcut) {
        let source = CGEventSource(stateID: .privateState)
        for event in shortcut.keyboardEvents(source: source) {
            event.post(tap: .cghidEventTap)
        }
    }
}
