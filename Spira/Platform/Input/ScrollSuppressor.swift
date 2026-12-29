import AppKit
import ApplicationServices
import Foundation

/// A dedicated event-tap thread keeps pointer suppression independent of SwiftUI rendering.
final class ScrollSuppressor {
    // Gesture carrier 29 includes rotate, magnify and other subtypes. Classify before dropping.
    static let eventsOfInterest: CGEventMask = [
        CGEventType.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
        .otherMouseDown, .otherMouseUp, .mouseMoved, .leftMouseDragged,
        .rightMouseDragged, .otherMouseDragged, .scrollWheel
    ].reduce((CGEventMask(1) << 34) | (CGEventMask(1) << 29) | (CGEventMask(1) << 18)) { $0 | (CGEventMask(1) << $1.rawValue) }
    var onMouseDown: (() -> Void)?
    struct RotationTarget: Equatable { let processID: Int32; let bundleIdentifier: String }
    struct RotationTicket: Equatable { let generation: UInt64; let processID: Int32 }
    var onRotationInterruption: (() -> Void)?
    private let rotationLock = NSLock()
    private var rotationEligibility = NativeRotationEligibility()
    private var rotationEnabled = false
    private var rotationGeneration: UInt64 = 0
    private var rotationTarget: RotationTarget?
    private var rotationSequence = NativeRotationSequence()
    private let foreground: () -> RotationTarget?
    private let lock = NSLock()
    private var nativeScrollEndHandler: ((TimeInterval) -> Void)?
    var onNativeScrollEnd: ((TimeInterval) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return nativeScrollEndHandler }
        set { lock.lock(); nativeScrollEndHandler = newValue; lock.unlock() }
    }
    private var active = false
    private var pointerFrozen = false
    private var frozenPosition: CGPoint?
    private let freezePreference: () -> Bool
    private let cursorPosition: () -> CGPoint?
    private let moveCursor: (CGPoint) -> Void
    private var momentumUntil = 0.0
    private var clickUpUntil = 0.0
    private var pressureUntil = 0.0
    private var suppressedClickDown = false
    private var tap: CFMachPort?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var starting = false
    init(freezePreference: @escaping () -> Bool,
         cursorPosition: @escaping () -> CGPoint? = { CGEvent(source: nil)?.location },
         moveCursor: @escaping (CGPoint) -> Void = { _ = CGWarpMouseCursorPosition($0) },
         foreground: @escaping () -> RotationTarget? = { nil }) {
        self.foreground = foreground
        self.freezePreference = freezePreference
        self.cursorPosition = cursorPosition
        self.moveCursor = moveCursor
    }
    // This state has a native-sequence lifetime, independent of Engine contact policy.
    func publishRotationEligibility(_ value: NativeRotationEligibility) {
        rotationLock.lock(); defer { rotationLock.unlock() }
        rotationGeneration &+= 1
        rotationEligibility = value
    }
    func setRotationEnabled(_ enabled: Bool) {
        rotationLock.lock(); defer { rotationLock.unlock() }
        if enabled != rotationEnabled { rotationGeneration &+= 1; rotationEnabled = enabled }
    }
    func invalidateRotation(focusChanged: Bool = false) {
        rotationLock.lock(); defer { rotationLock.unlock() }
        rotationGeneration &+= 1
        if focusChanged { rotationSequence.reset(); rotationTarget = nil }
    }
    private func updateRotationTarget(_ target: RotationTarget?) {
        if target != rotationTarget {
            rotationGeneration &+= 1; rotationSequence.reset(); rotationTarget = target
        }
    }
    func captureRotationTicket() -> RotationTicket? {
        guard isRunning else { return nil }
        let target = foreground()
        rotationLock.lock(); defer { rotationLock.unlock() }
        updateRotationTarget(target)
        guard let target, rotationEnabled, rotationEligibility.allows(target.bundleIdentifier), !rotationSequence.passing else { return nil }
        return .init(generation: rotationGeneration, processID: target.processID)
    }
    func isRotationTicketValid(_ ticket: RotationTicket?) -> Bool {
        guard let ticket, isRunning else { return false }
        let target = foreground()
        rotationLock.lock(); defer { rotationLock.unlock() }
        updateRotationTarget(target)
        return rotationEnabled && target?.processID == ticket.processID && ticket.generation == rotationGeneration
            && rotationEligibility.allows(target?.bundleIdentifier) && !rotationSequence.passing
    }
    /// Typed event facts keep native conversion out of deterministic ownership tests.
    func swallowRotation(phase: NativeRotationSequence.Phase, target: RotationTarget?, eventProcessID: Int32 = 0) -> Bool {
        rotationLock.lock()
        updateRotationTarget(target)
        guard let target, eventProcessID == 0 || eventProcessID == target.processID else {
            rotationGeneration &+= 1; rotationSequence.reset()
            rotationLock.unlock(); onRotationInterruption?(); return false
        }
        let hadSequence = rotationSequence.processID != nil
        let drop = rotationSequence.process(phase, processID: target.processID,
            eligible: rotationEnabled && rotationEligibility.allows(target.bundleIdentifier))
        let orphan = !hadSequence && phase != .began
        if orphan { rotationGeneration &+= 1 }
        rotationLock.unlock()
        if orphan { onRotationInterruption?() }
        return drop
    }
    static func rotationPhase(_ event: NSEvent) -> NativeRotationSequence.Phase {
        if event.phase.contains(.began) { return .began }
        if event.phase.contains(.cancelled) { return .cancelled }
        if event.phase.contains(.ended) { return .ended }
        if event.phase.contains(.changed) || event.phase.contains(.stationary) { return .changed }
        return .unspecified
    }
    private func interrupted() {
        invalidateRotation(focusChanged: true)
        onRotationInterruption?()
    }
    private var currentTap: CFMachPort? {
        lock.lock(); defer { lock.unlock() }
        return tap
    }
    /// Apply the coordinator's complete policy atomically; candidate-to-active
    /// transitions retain their cursor anchor without an intermediate release.
    func setPolicy(_ policy: InteractionInputPolicy) {
        lock.lock(); defer { lock.unlock() }
        updateActive(policy.suppress)
        updatePointerFreeze(policy.pointerFrozen && (policy.freezePointer ?? freezePreference()))
    }
    private func updateActive(_ value: Bool) {
        if active && !value {
            let now = CFAbsoluteTimeGetCurrent()
            momentumUntil = now + 0.35; pressureUntil = now + 0.25
            if suppressedClickDown { clickUpUntil = now + 0.4 }
        }
        active = value
    }
    // Called under the lock. Keep the same Quartz global coordinate across activation.
    private func updatePointerFreeze(_ value: Bool) {
        if value && !pointerFrozen { frozenPosition = cursorPosition() }
        if !value { frozenPosition = nil }
        pointerFrozen = value
    }
    func swallow(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type.rawValue == 29 || type.rawValue == 18 {
            guard let native = NSEvent(cgEvent: event), native.type == .rotate else { return false }
            return swallowRotation(phase: Self.rotationPhase(native), target: foreground(),
                eventProcessID: Int32(clamping: event.getIntegerValueField(.eventTargetUnixProcessID)))
        }
        lock.lock(); defer { lock.unlock() }
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            if active { suppressedClickDown = true; return true }
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            if active || (suppressedClickDown && CFAbsoluteTimeGetCurrent() < clickUpUntil) {
                suppressedClickDown = false
                return true
            }
            suppressedClickDown = false
        default: break
        }
        if type.rawValue == 34, active || CFAbsoluteTimeGetCurrent() < pressureUntil {
            return true // pressure event, observed before suppression
        }
        if pointerFrozen {
            switch type {
            case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
                // Session-tap suppression alone does not restore the visible cursor.
                if let frozenPosition {
                    event.location = frozenPosition
                    moveCursor(frozenPosition)
                }
                return true
            default: break
            }
        }
        guard type == .scrollWheel else { return false }
        if active { return true }
        return type == .scrollWheel && CFAbsoluteTimeGetCurrent() < momentumUntil && event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
    }
    /// Serialize admission with policy changes; never complete a click swallowed by Spira.
    @discardableResult func releaseNativeDragIfUnclaimed(valid: () -> Bool,
                                                        post: () -> Void = ScrollSuppressor.postLeftMouseUp) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !active, !pointerFrozen, !suppressedClickDown, valid() else { return false }
        post()
        return true
    }

    static func postLeftMouseUp() {
        guard let current = CGEvent(source: nil),
              let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp,
                                  mouseCursorPosition: current.location, mouseButton: .left) else { return }
        event.post(tap: .cghidEventTap)
    }

    func start() {
        guard !RuntimeEnvironment.isPreviewHost else { return }
        if let tap = currentTap {
            if CFMachPortIsValid(tap) { CGEvent.tapEnable(tap: tap, enable: true); return }
            stop()
        }
        lock.lock()
        guard !starting else { lock.unlock(); return }
        starting = true
        tap = nil
        lock.unlock()
        let worker = Thread { [weak self] in self?.runTap() }
        worker.name = "tw.com.prizm.spira.event-tap"
        worker.qualityOfService = .userInteractive
        lock.lock()
        tapThread = worker
        lock.unlock()
        worker.start()
    }

    /// Quartz dispatches through the context of the instance that created this tap.
    static let eventCallback: CGEventTapCallBack = { _, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let suppressor = Unmanaged<ScrollSuppressor>.fromOpaque(context).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            suppressor.interrupted()
            if let tap = suppressor.currentTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if type == .leftMouseDown || type == .rightMouseDown { suppressor.onMouseDown?() }
        guard !suppressor.swallow(type, event) else { return nil }
        if type == .scrollWheel,
           event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0,
           event.getIntegerValueField(.scrollWheelEventScrollPhase) == Int64(CGScrollPhase.ended.rawValue),
           event.getIntegerValueField(.scrollWheelEventMomentumPhase) == Int64(CGMomentumScrollPhase.none.rawValue) {
            suppressor.onNativeScrollEnd?(Double(event.timestamp) / 1_000_000_000)
        }
        return Unmanaged.passUnretained(event)
    }

    private func runTap() {
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                            place: .headInsertEventTap,
                                            options: .defaultTap,
                                            eventsOfInterest: Self.eventsOfInterest,
                                            callback: Self.eventCallback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            lock.lock()
            starting = false
            tapThread = nil
            lock.unlock()
            return
        }
        let runLoop = CFRunLoopGetCurrent()
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(runLoop, source, .commonModes)
        lock.lock()
        tap = port
        tapRunLoop = runLoop
        starting = false
        lock.unlock()
        CGEvent.tapEnable(tap: port, enable: true)
        withExtendedLifetime(self) { CFRunLoopRun() }
    }

    func stop() {
        setRotationEnabled(false)
        invalidateRotation(focusChanged: true)
        lock.lock()
        let port = tap
        let runLoop = tapRunLoop
        tap = nil
        tapRunLoop = nil
        starting = false
        active = false
        updatePointerFreeze(false)
        momentumUntil = 0; clickUpUntil = 0; pressureUntil = 0; suppressedClickDown = false
        lock.unlock()
        if let port { CFMachPortInvalidate(port) }
        if let runLoop { CFRunLoopStop(runLoop) }
    }
    var isRunning: Bool {
        guard let tap = currentTap else { return false }
        return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
    }
}
