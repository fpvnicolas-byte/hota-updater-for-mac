import Foundation
import IOKit
import IOKit.hid

/// Acesso USB HID via IOKit. Tudo roda no run loop principal:
/// o macOS avisa quando o carregador é plugado ou removido.
final class HIDTransport {
    var onConnect: (() -> Void)?
    var onDisconnect: (() -> Void)?
    var onBytes: (([UInt8]) -> Void)?

    private let manager: IOHIDManager
    private var device: IOHIDDevice?
    private let bufferSize = 256
    private let buffer: UnsafeMutablePointer<UInt8>

    var isConnected: Bool { device != nil }

    init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    }

    func start() {
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: Hota.vendorID,
            kIOHIDProductIDKey as String: Hota.productID,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            guard let ctx = ctx else { return }
            Unmanaged<HIDTransport>.fromOpaque(ctx).takeUnretainedValue().attached(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx = ctx else { return }
            Unmanaged<HIDTransport>.fromOpaque(ctx).takeUnretainedValue().removed(device)
        }, context)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func attached(_ dev: IOHIDDevice) {
        guard device == nil else { return }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return }
        device = dev
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(dev, buffer, bufferSize, { ctx, _, _, _, _, report, length in
            guard let ctx = ctx, length > 0 else { return }
            let me = Unmanaged<HIDTransport>.fromOpaque(ctx).takeUnretainedValue()
            me.onBytes?(Array(UnsafeBufferPointer(start: report, count: length)))
        }, context)
        onConnect?()
    }

    private func removed(_ dev: IOHIDDevice) {
        guard let current = device, CFEqual(current, dev) else { return }
        device = nil
        onDisconnect?()
    }

    /// Envia um report de saída (64 bytes, report ID 0).
    func write(_ bytes: [UInt8]) -> Bool {
        guard let dev = device else { return false }
        return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, bytes, bytes.count) == kIOReturnSuccess
    }
}
