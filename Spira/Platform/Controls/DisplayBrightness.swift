import CoreGraphics
import Darwin

enum DisplayBrightness {
    /// Capture once per gesture. Every operation stays on this display, even if the main display changes.
    struct Target {
        let displayID: CGDirectDisplayID
        let isBuiltIn: Bool
        private let supportsControl: () -> Bool
        private let isOnline: (CGDirectDisplayID) -> Bool
        private let readValue: (CGDirectDisplayID) -> Float?
        private let writeValue: (Float, CGDirectDisplayID) -> Bool

        init(displayID: CGDirectDisplayID, isBuiltIn: Bool = false,
             supportsControl: @escaping () -> Bool = { true },
             isOnline: @escaping (CGDirectDisplayID) -> Bool,
             read: @escaping (CGDirectDisplayID) -> Float?,
             write: @escaping (Float, CGDirectDisplayID) -> Bool) {
            self.displayID = displayID
            self.isBuiltIn = isBuiltIn
            self.supportsControl = supportsControl
            self.isOnline = isOnline
            readValue = read
            writeValue = write
        }

        var isAvailable: Bool { isOnline(displayID) }
        var isControlSupported: Bool { supportsControl() }

        func read() -> Float? {
            guard isOnline(displayID), supportsControl(), let value = readValue(displayID),
                  value.isFinite, (0...1).contains(value) else { return nil }
            return value
        }

        func write(_ value: Float) -> Bool {
            guard value.isFinite, (0...1).contains(value), isOnline(displayID), supportsControl() else { return false }
            return writeValue(value, displayID)
        }
    }

    static func captureMainDisplay() -> Target {
        let display = CGMainDisplayID()
        return Target(displayID: display, isBuiltIn: CGDisplayIsBuiltin(display) != 0,
               supportsControl: { get != nil && set != nil }, isOnline: { CGDisplayIsOnline($0) != 0 },
               read: read, write: { write($0, display: $1) })
    }

    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let get: Get? = symbol("DisplayServicesGetBrightness", Get.self)
    private static let set: Set? = symbol("DisplayServicesSetBrightness", Set.self)

    private static func symbol<T>(_ name: String, _: T.Type) -> T? {
        guard let handle, let value = dlsym(handle, name) else { return nil }
        return unsafeBitCast(value, to: T.self)
    }
    private static func read(_ display: CGDirectDisplayID) -> Float? {
        var value: Float = 0
        return get?(display, &value) == 0 ? value : nil
    }
    private static func write(_ value: Float, display: CGDirectDisplayID) -> Bool {
        set?(display, value) == 0
    }
}
