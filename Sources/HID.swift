import Foundation
import IOKit.hid

struct Endpoint {
    let device: IOHIDDevice
    let registry: UInt64
    let group: String
    let signature: String
    let name: String
    let transport: String

    init?(_ device: IOHIDDevice) {
        func property(_ key: String) -> AnyObject? { IOHIDDeviceGetProperty(device, key as CFString) }
        func number(_ key: String) -> Int { (property(key) as? NSNumber)?.intValue ?? 0 }
        let transport = property(kIOHIDTransportKey) as? String ?? ""
        guard ["usb", "bluetooth", "bluetooth low energy", "bluetoothle", "ble", "i2c", "spi"].contains(transport.lowercased()),
              number(kIOHIDBuiltInKey) == 0 else { return nil }
        let name = property(kIOHIDProductKey) as? String ?? "External controller"
        var registry: UInt64 = 0
        let service = IOHIDDeviceGetService(device)
        guard IORegistryEntryGetRegistryEntryID(service, &registry) == KERN_SUCCESS else { return nil }
        let serial = property(kIOHIDSerialNumberKey) as? String ?? ""
        let location = number(kIOHIDLocationIDKey)
        let address = property("DeviceAddress") as? String ?? ""
        let identity: String
        if !serial.isEmpty { identity = "serial-\(serial)" }
        else if !address.isEmpty { identity = "address-\(address)" }
        else if location != 0 { identity = "port-\(location)" }
        else { identity = "registry-\(registry)" }
        group = "\(transport)/\(number(kIOHIDVendorIDKey))/\(number(kIOHIDProductIDKey))/\(identity)"
        let interface = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "bInterfaceNumber" as CFString,
            kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? NSNumber
        signature = "\(interface?.intValue ?? -1)/\(number(kIOHIDPrimaryUsagePageKey))/\(number(kIOHIDPrimaryUsageKey))"
        self.device = device
        self.registry = registry
        self.name = name
        self.transport = transport
    }

    static func input(_ element: IOHIDElement, signature: String) -> InputID? {
        let page = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let kind = IOHIDElementGetType(element)
        guard (1...4).contains(kind.rawValue), usage > 0, usage != UInt32.max else { return nil }
        let wheel = (page == 1 && usage == 0x38) || (page == 12 && usage == 0x238)
        let binary = IOHIDElementGetLogicalMin(element) == 0 && IOHIDElementGetLogicalMax(element) == 1
        guard wheel || kind == kIOHIDElementTypeInput_Button || binary || [7, 9, 12].contains(page) else { return nil }
        // Keyboard usages 1–3 signal rollover/errors.
        guard page != 7 || usage >= 4 else { return nil }
        return InputID(endpoint: signature, report: IOHIDElementGetReportID(element),
                       cookie: IOHIDElementGetCookie(element), page: page, usage: usage, direction: wheel ? 1 : 0)
    }
}

final class HID {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDManagerOptions.independentDevices.rawValue)
    private(set) var endpoints: [UInt64: Endpoint] = [:]
    private struct Session {
        let endpoint: Endpoint
        let exclusive: Bool
        var inputState = InputState()
    }
    private var sessions: [UInt64: Session] = [:]
    var closed: ((Endpoint) -> Void)?
    var released: ((String, InputID) -> Void)?
    var modifierPressed: ((String, InputID) -> Void)?
    var changed: (() -> Void)?
    var received: ((String, InputEvent) -> Void)?

    init() {
        IOHIDManagerSetDeviceMatching(manager, nil)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            guard let context, let endpoint = Endpoint(device) else { return }
            let hid = Unmanaged<HID>.fromOpaque(context).takeUnretainedValue()
            hid.endpoints[endpoint.registry] = endpoint
            hid.changed?()
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            let hid = Unmanaged<HID>.fromOpaque(context).takeUnretainedValue()
            guard let entry = hid.endpoints.values.first(where: { $0.device == device }) else { return }
            hid.close(entry.registry)
            hid.endpoints.removeValue(forKey: entry.registry)
            hid.changed?()
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        if let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
            for device in devices {
                if let endpoint = Endpoint(device) { endpoints[endpoint.registry] = endpoint }
            }
        }
    }

    private func close(_ id: UInt64) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        closed?(session.endpoint)
        let device = session.endpoint.device
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceRegisterInputValueCallback(device, nil, nil)
        IOHIDDeviceClose(device, 0)
    }

    func configure(groups: [String: Bool]) -> [String: String] {
        for (id, session) in sessions where groups[session.endpoint.group] != session.exclusive { close(id) }
        var failures: [String: String] = [:]
        for endpoint in endpoints.values {
            guard let exclusive = groups[endpoint.group], sessions[endpoint.registry] == nil else { continue }
            // Skip configuration-only interfaces that expose no usable controls.
            let elements = IOHIDDeviceCopyMatchingElements(endpoint.device, nil, 0) as? [IOHIDElement] ?? []
            guard elements.contains(where: { Endpoint.input($0, signature: endpoint.signature) != nil }) else { continue }
            let options = exclusive ? UInt32(kIOHIDOptionsTypeSeizeDevice) : 0
            let result = IOHIDDeviceOpen(endpoint.device, options)
            guard result == kIOReturnSuccess else {
                failures[endpoint.group] = String(format: "Couldn’t open %@ (0x%08X). Check Input Monitoring or close another device utility.", endpoint.name, result)
                continue
            }
            sessions[endpoint.registry] = Session(endpoint: endpoint, exclusive: exclusive)
            IOHIDDeviceRegisterInputValueCallback(endpoint.device, { context, status, _, value in
                guard let context, status == kIOReturnSuccess else { return }
                Unmanaged<HID>.fromOpaque(context).takeUnretainedValue().handle(value)
            }, Unmanaged.passUnretained(self).toOpaque())
            IOHIDDeviceScheduleWithRunLoop(endpoint.device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        }
        for group in groups.keys where !sessions.values.contains(where: { $0.endpoint.group == group }) && failures[group] == nil {
            failures[group] = "This device exposes no supported button or wheel elements."
        }
        // A partially opened composite device must not stay seized on failure.
        for (id, session) in sessions where failures[session.endpoint.group] != nil { close(id) }
        return failures
    }

    private func handle(_ value: IOHIDValue) {
        guard IOHIDValueGetLength(value) <= MemoryLayout<Int>.size else { return }
        let element = IOHIDValueGetElement(value)
        let device = IOHIDElementGetDevice(element)
        var id: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id) == KERN_SUCCESS,
              let endpoint = sessions[id]?.endpoint, let input = Endpoint.input(element, signature: endpoint.signature) else { return }
        let integer = IOHIDValueGetIntegerValue(value)
        if input.direction == 0 && integer == 0 {
            released?(endpoint.group, input)
        } else if input.isModifier && integer != 0 {
            modifierPressed?(endpoint.group, input)
        }
        if let event = sessions[id]?.inputState.receive(input, value: integer) {
            received?(endpoint.group, event)
        }
    }
}
