import AppKit
import Foundation
import Darwin
import OSLog

private enum MT {
    typealias Device = UnsafeMutableRawPointer
    typealias Callback = @convention(c) (Device?, UnsafeMutablePointer<SpiraMTTouch>?, Int32, Double, Int32) -> Int32
    typealias List = @convention(c) () -> Unmanaged<CFMutableArray>?
    typealias Register = @convention(c) (Device, Callback) -> Void
    typealias Start = @convention(c) (Device, Int32) -> Int32
    typealias Stop = @convention(c) (Device) -> Void
    typealias DeviceID = @convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32
    static let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    static func symbol<T>(_ name: String, _: T.Type) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
    static let list = symbol("MTDeviceCreateList", List.self)
    static let register = symbol("MTRegisterContactFrameCallback", Register.self)
    static let unregister = symbol("MTUnregisterContactFrameCallback", Register.self)
    static let start = symbol("MTDeviceStart", Start.self)
    static let stop = symbol("MTDeviceStop", Stop.self)
    static let deviceID = symbol("MTDeviceGetDeviceID", DeviceID.self)
}

/// Owns the private framework device references and converts callback memory into value frames.
final class TrackpadManager {
    static let shared = TrackpadManager()
    private var onSessionChangedHandler: (() -> Void)?
    var onSessionChanged: (() -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return onSessionChangedHandler }
        set { lock.lock(); onSessionChangedHandler = newValue; lock.unlock() }
    }
    private var onSessionWillChangeHandler: (() -> Void)?
    var onSessionWillChange: (() -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return onSessionWillChangeHandler }
        set { lock.lock(); onSessionWillChangeHandler = newValue; lock.unlock() }
    }
    private var onReadinessChangedHandler: (() -> Void)?
    var onReadinessChanged: (() -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return onReadinessChangedHandler }
        set { lock.lock(); onReadinessChangedHandler = newValue; lock.unlock() }
    }
    private var onFrameHandler: ((TouchFrame) -> Void)?
    var onFrame: ((TouchFrame) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return onFrameHandler }
        set { lock.lock(); onFrameHandler = newValue; lock.unlock() }
    }
    private var owner: CFArray?
    private var devices: [MT.Device] = []
    private let callbackQueue = DispatchQueue(label: "tw.com.prizm.spira.trackpad", qos: .userInteractive)
    private var contactDevices: Set<UInt> = []
    private var liftWork: [UInt: DispatchWorkItem] = [:]
    private let lock = NSLock()
    private var hardwareIDs: [UInt: UInt64] = [:]
    private var wakeObserver: NSObjectProtocol?
    private var rescanTimer: Timer?
    private var readiness = TouchInputReadiness()
    private var lastCallbackTime: TimeInterval?
    private var activeDeviceIDs: Set<UInt> = []
    private let recoveryLog = Logger(subsystem: "tw.com.prizm.spira", category: "TouchInput")
    var runtimeSnapshot: TouchRuntimeSnapshot {
        lock.lock(); defer { lock.unlock() }
        return .init(hardwareAvailable: isAvailable, deviceConnected: !activeDeviceIDs.isEmpty, readiness: readiness)
    }
    private var inputReadiness: TouchInputReadiness {
        lock.lock(); defer { lock.unlock() }
        return readiness
    }
    var deviceConnected: Bool {
        lock.lock(); defer { lock.unlock() }
        return !activeDeviceIDs.isEmpty
    }
    var isAvailable: Bool { MT.handle != nil && MT.list != nil && MT.register != nil && MT.start != nil }

    private static let callback: MT.Callback = { device, pointer, count, _, _ in
        guard let device else { return 0 }
        let trace = TriggerLatency.shared.begin()
        var fingers: [Finger] = []
        if let pointer, count > 0 {
            for i in 0..<Int(count) {
                let touch = pointer[i]
                guard Finger.isActiveTouchState(touch.state) else { continue }
                fingers.append(Finger(id: touch.pathIndex,
                                      x: Double(touch.normalized.position.x),
                                      y: Double(touch.normalized.position.y),
                                      state: touch.state))
            }
        }
        // Use the same uptime clock as NSEvent.timestamp rather than relying on
        // the private framework's undocumented callback timestamp timebase.
        TrackpadManager.shared.receive(TouchFrame(deviceID: UInt(bitPattern: device), trace: trace,
                                                   time: ProcessInfo.processInfo.systemUptime, fingers: fingers, rawContactCount: Int(count)))
        return 0
    }

    func isDeviceConnected(_ deviceID: UInt) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return activeDeviceIDs.contains(deviceID)
    }

    func hardwareID(for deviceID: UInt) -> UInt64? {
        lock.lock(); defer { lock.unlock() }
        return hardwareIDs[deviceID]
    }

    private func receive(_ frame: TouchFrame) {
        TriggerLatency.shared.mark(frame.trace, .copied)
        lock.lock()
        guard activeDeviceIDs.contains(frame.deviceID) else { lock.unlock(); return }
        lastCallbackTime = frame.time
        let session = readiness.session
        lock.unlock()
        TriggerLatency.shared.mark(frame.trace, .callbackQueued)
        callbackQueue.async { [weak self] in
            guard let self else { return }
            TriggerLatency.shared.mark(frame.trace, .callbackStarted)
            self.lock.lock()
            guard self.readiness.session == session, self.activeDeviceIDs.contains(frame.deviceID) else {
                self.lock.unlock(); return
            }
            let hadFrame = self.readiness.hasReceivedFrame, hadContact = self.readiness.hasReceivedContact
            self.readiness.receive(frame)
            let changed = hadFrame != self.readiness.hasReceivedFrame || hadContact != self.readiness.hasReceivedContact
            self.lock.unlock()
            self.liftWork.removeValue(forKey: frame.deviceID)?.cancel()
            let hadDeviceContact = self.contactDevices.contains(frame.deviceID)
            let liveContact = frame.fingers.contains { Finger.isActiveTouchState($0.state) && $0.state != 5 && $0.x.isFinite && $0.y.isFinite }
            if liveContact { self.contactDevices.insert(frame.deviceID) }
            else { self.contactDevices.remove(frame.deviceID) }
            self.onFrame?(frame)
            if changed || (!hadDeviceContact && liveContact) { self.onReadinessChanged?() }
            if !frame.fingers.isEmpty {
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    guard self.inputReadiness.session == session else { return }
                    self.liftWork[frame.deviceID] = nil
                    self.contactDevices.remove(frame.deviceID)
                    self.onFrame?(TouchFrame(deviceID: frame.deviceID, time: frame.time + 0.30,
                                             fingers: [], isTimeout: true))
                }
                self.liftWork[frame.deviceID] = work
                self.callbackQueue.asyncAfter(deadline: .now() + 0.30, execute: work)
            }
        }
    }

    @MainActor func recoverAfterNativeActivity(at time: TimeInterval) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let shouldRecover = !activeDeviceIDs.isEmpty && readiness.claimRecovery(afterActivityAt: time, now: now)
        let callbackAge = lastCallbackTime.map { now - $0 } ?? -1
        let contactAge = readiness.lastContactTime.map { now - $0 } ?? -1
        lock.unlock()
        guard shouldRecover else { return }
        recoveryLog.notice("Reconnecting touch input after native scroll; callback age: \(callbackAge, privacy: .public), accepted contact age: \(contactAge, privacy: .public)")
        start()
    }

    func start() {
        guard !RuntimeEnvironment.isPreviewHost else { return }
        stop()
        defer { onReadinessChanged?() }
        guard let array = MT.list?()?.takeRetainedValue() else { return }
        owner = array // CFArray owns device refs until every MTDeviceStop completes.
        for i in 0..<CFArrayGetCount(array) {
            guard let value = CFArrayGetValueAtIndex(array, i) else { continue }
            let device = UnsafeMutableRawPointer(mutating: value)
            lock.lock(); activeDeviceIDs.insert(UInt(bitPattern: device)); lock.unlock()
            MT.register?(device, Self.callback)
            if MT.start?(device, 0) == 0 {
                devices.append(device)
                var id: UInt64 = 0
                if MT.deviceID?(device, &id) == 0 {
                    lock.lock(); hardwareIDs[UInt(bitPattern: device)] = id; lock.unlock()
                }
            } else {
                lock.lock(); activeDeviceIDs.remove(UInt(bitPattern: device)); lock.unlock()
                MT.unregister?(device, Self.callback)
            }
        }
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.start() }
        }
        if rescanTimer == nil {
            rescanTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
                guard let self, let list = MT.list?()?.takeRetainedValue() else { return }
                let discovered = (0..<CFArrayGetCount(list)).map { index -> UInt64? in
                    guard let value = CFArrayGetValueAtIndex(list, index) else { return nil }
                    var id: UInt64 = 0
                    guard MT.deviceID?(UnsafeMutableRawPointer(mutating: value), &id) == 0 else { return nil }
                    return id
                }
                let registered = self.devices.map { self.hardwareID(for: UInt(bitPattern: $0)) }
                // Reconnection can replace a device without changing the list's count.
                // Pointer identity cannot be used: every enumeration creates new refs.
                if TouchDeviceInventory(discovered) != TouchDeviceInventory(registered) { self.start() }
            }
        }
    }

    func stop() {
        onSessionWillChange?()
        rescanTimer?.invalidate(); rescanTimer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        lock.lock()
        readiness.beginSession(at: ProcessInfo.processInfo.systemUptime)
        lastCallbackTime = nil
        activeDeviceIDs.removeAll()
        lock.unlock()
        callbackQueue.sync {
            for item in liftWork.values { item.cancel() }
            liftWork.removeAll()
            contactDevices.removeAll()
        }
        for device in devices {
            MT.unregister?(device, Self.callback)
            MT.stop?(device)
        }
        devices.removeAll()
        owner = nil
        lock.lock(); hardwareIDs.removeAll(); lock.unlock()
        onSessionChanged?()
    }
}
