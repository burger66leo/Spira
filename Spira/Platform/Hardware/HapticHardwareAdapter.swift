import AppKit
import Darwin

/// Executes one hardware pulse. Device lookup and interaction lifetime belong to App composition.
final class HapticHardwareAdapter {
    private typealias Create = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias OpenClose = @convention(c) (CFTypeRef) -> Int32
    private typealias Actuate = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private let create = HapticHardwareAdapter.symbol("MTActuatorCreateFromDeviceID", Create.self)
    private let open = HapticHardwareAdapter.symbol("MTActuatorOpen", OpenClose.self)
    private let close = HapticHardwareAdapter.symbol("MTActuatorClose", OpenClose.self)
    private let actuate = HapticHardwareAdapter.symbol("MTActuatorActuate", Actuate.self)

    func pulse(hardwareID: UInt64?) -> Bool {
        guard let hardwareID, let close, let actuator = create?(hardwareID)?.takeRetainedValue(),
              open?(actuator) == 0 else { return false }
        defer { _ = close(actuator) }
        // Observed Force Touch handles are single-use; Swift releases this retained handle.
        return actuate?(actuator, 4, 0, 0, 0) == 0
    }

    static func systemPulse() {
        dispatchPrecondition(condition: .onQueue(.main))
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    private static func symbol<T>(_ name: String, _: T.Type) -> T? {
        guard let handle, let value = dlsym(handle, name) else { return nil }
        return unsafeBitCast(value, to: T.self)
    }
}
