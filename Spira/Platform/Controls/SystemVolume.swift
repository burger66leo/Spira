import CoreAudio
import Darwin

enum SystemVolume {
    /// CoreAudio calls are injected for device-free capability and call-budget tests.
    struct Operations {
        var defaultDevice: () -> AudioObjectID?
        var isAlive: (AudioObjectID) -> Bool
        var hasProperty: (AudioObjectID, AudioObjectPropertySelector) -> Bool
        var isSettable: (AudioObjectID, AudioObjectPropertySelector) -> Bool
        var read: (AudioObjectID, AudioObjectPropertySelector) -> Float?
        var write: (AudioObjectID, AudioObjectPropertySelector, Float) -> Bool
        static let live = Self(defaultDevice: SystemVolume.resolveDevice, isAlive: SystemVolume.isAlive,
            hasProperty: SystemVolume.hasProperty, isSettable: SystemVolume.isSettable,
            read: SystemVolume.read, write: SystemVolume.write)
    }

    struct Target {
        let deviceID: AudioObjectID
        private let operations: Operations
        private let readable: [AudioObjectPropertySelector]
        private let writable: [AudioObjectPropertySelector]

        fileprivate init(deviceID: AudioObjectID, operations: Operations) {
            self.deviceID = deviceID; self.operations = operations
            readable = SystemVolume.selectors.filter { operations.hasProperty(deviceID, $0) }
            writable = readable.filter { operations.isSettable(deviceID, $0) }
        }

        var isAvailable: Bool { operations.isAlive(deviceID) }
        // The session checks availability before reading. HAL reads/writes themselves fail on
        // target loss; repeating that query inside each operation only adds synchronous IPC.
        func read() -> Float? {
            for selector in readable {
                if let value = operations.read(deviceID, selector) { return value }
            }
            return nil
        }
        func write(_ value: Float) -> Bool {
            guard value.isFinite, (0...1).contains(value) else { return false }
            for selector in writable {
                if operations.write(deviceID, selector, value) { return true }
            }
            return false
        }
    }

    static func captureTarget(operations: Operations = .live) -> Target? {
        operations.defaultDevice().map { Target(deviceID: $0, operations: operations) }
    }

    private static let virtualMainVolume = AudioObjectPropertySelector(0x766D_7663)
    private static let selectors = [virtualMainVolume, kAudioDevicePropertyVolumeScalar]

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func resolveDevice() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static func isAlive(device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsAlive,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var alive: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &alive) == noErr && alive != 0
    }

    private static func hasProperty(device: AudioObjectID, selector: AudioObjectPropertySelector) -> Bool {
        var address = address(selector)
        return AudioObjectHasProperty(device, &address)
    }

    private static func isSettable(device: AudioObjectID, selector: AudioObjectPropertySelector) -> Bool {
        var address = address(selector), settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private static func read(device: AudioObjectID, selector: AudioObjectPropertySelector) -> Float? {
        var address = address(selector), value: Float = 0
        var size = UInt32(MemoryLayout<Float>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write(device: AudioObjectID, selector: AudioObjectPropertySelector, value: Float) -> Bool {
        var address = address(selector), value = value
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float>.size), &value) == noErr
    }
}
