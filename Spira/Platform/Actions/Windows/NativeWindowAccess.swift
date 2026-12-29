import AppKit
import ApplicationServices
import Darwin

struct NativeWindowTarget: Equatable {
    let pid: pid_t
    let launchDate: Date
    let element: AXUIElement?
    var fixtureID = UUID()
    static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.pid == rhs.pid, lhs.launchDate == rhs.launchDate else { return false }
        if let left = lhs.element, let right = rhs.element { return CFEqual(left, right) }
        return lhs.element == nil && rhs.element == nil && lhs.fixtureID == rhs.fixtureID
    }
}

/// Injectable, synchronous transport used only on the bounded native window worker.
struct NativeWindowAccess {
    static let messageTimeout: Float = 0.1
    var permitted: () -> Bool
    var foregroundPID: () -> pid_t?
    var focused: (pid_t) -> NativeWindowTarget?
    var frame: (NativeWindowTarget) -> CGRect?
    var writable: (NativeWindowTarget) -> Bool
    var size: (NativeWindowTarget, CGSize) -> Bool
    var position: (NativeWindowTarget, CGPoint) -> Bool
    var fullScreen: (NativeWindowTarget) -> Bool? = { _ in false }
    var fullScreenWritable: (NativeWindowTarget) -> Bool = { _ in false }
    var setFullScreen: (NativeWindowTarget, Bool) -> Bool = { _, _ in false }

    static let live = live(readFailure: nil)

    /// Optional diagnostics observe failed AX reads without issuing another system query.
    static func live(readFailure: ((String, AXError) -> Void)?) -> Self {
        func read(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
            value(element, attribute, readFailure: readFailure)
        }
        return Self(permitted: { AXIsProcessTrusted() }, foregroundPID: {
            let system = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(system, messageTimeout)
            var raw: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &raw)
            guard status == .success else {
                readFailure?(kAXFocusedApplicationAttribute, status)
                return foregroundFallback(after: status, workspacePID: NSWorkspace.shared.frontmostApplication?.processIdentifier)
            }
            guard let application = raw, CFGetTypeID(application) == AXUIElementGetTypeID() else { return nil }
            var pid: pid_t = 0
            return AXUIElementGetPid(application as! AXUIElement, &pid) == .success && pid > 0 ? pid : nil
        }, focused: { pid in
            // AX writes to this process are dispatched directly into AppKit on the worker.
            // Reject self-targeting rather than invoking NSWindow off its main thread.
            guard pid != getpid(), let launch = processStart(pid) else { return nil }
            let application = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(application, messageTimeout)
            guard let raw = read(application, kAXFocusedWindowAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
            let window = raw as! AXUIElement
            AXUIElementSetMessagingTimeout(window, messageTimeout)
            var ownerPID: pid_t = 0
            guard AXUIElementGetPid(window, &ownerPID) == .success, ownerPID == pid else { return nil }
            return .init(pid: pid, launchDate: launch, element: window)
        }, frame: { target in
            guard let element = target.element,
                  let rawPosition = read(element, kAXPositionAttribute), CFGetTypeID(rawPosition) == AXValueGetTypeID(),
                  let rawSize = read(element, kAXSizeAttribute), CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
            var point = CGPoint.zero, size = CGSize.zero
            guard AXValueGetValue(rawPosition as! AXValue, .cgPoint, &point), AXValueGetValue(rawSize as! AXValue, .cgSize, &size) else { return nil }
            let frame = CGRect(origin: point, size: size)
            return WindowGeometry.valid(frame) ? frame : nil
        }, writable: { target in
            guard let element = target.element,
                  read(element, kAXRoleAttribute) as? String == kAXWindowRole,
                  read(element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
                  read(element, kAXMinimizedAttribute) as? Bool == false,
                  let fullscreen = read(element, "AXFullScreen") as? Bool, !fullscreen else { return false }
            // Fail closed for sheets, unsupported fullscreen state and fixed-size windows.
            for attribute in [kAXPositionAttribute, kAXSizeAttribute] {
                var settable: DarwinBoolean = false
                guard AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success, settable.boolValue else { return false }
            }
            return true
        }, size: { target, size in
            guard let element = target.element else { return false }
            var value = size
            guard let wrapped = AXValueCreate(.cgSize, &value) else { return false }
            return AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, wrapped) == .success
        }, position: { target, point in
            guard let element = target.element else { return false }
            var value = point
            guard let wrapped = AXValueCreate(.cgPoint, &value) else { return false }
            return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, wrapped) == .success
        }, fullScreen: { target in
            guard let element = target.element else { return nil }
            return read(element, "AXFullScreen") as? Bool
        }, fullScreenWritable: { target in
            guard let element = target.element,
                  read(element, kAXRoleAttribute) as? String == kAXWindowRole,
                  read(element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
                  read(element, kAXMinimizedAttribute) as? Bool == false else { return false }
            var settable: DarwinBoolean = false
            return AXUIElementIsAttributeSettable(element, "AXFullScreen" as CFString, &settable) == .success && settable.boolValue
        }, setFullScreen: { target, enabled in
            guard let element = target.element else { return false }
            return AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, enabled ? kCFBooleanTrue : kCFBooleanFalse) == .success
        })
    }

    /// Some apps omit the system-wide AX value while still exposing their focused window.
    static func foregroundFallback(after status: AXError, workspacePID: @autoclosure () -> pid_t?) -> pid_t? {
        guard status == .noValue, let pid = workspacePID(), pid > 0 else { return nil }
        return pid
    }

    private static func value(_ element: AXUIElement, _ attribute: String, readFailure: ((String, AXError) -> Void)?) -> CFTypeRef? {
        var result: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &result)
        guard status == .success else { readFailure?(attribute, status); return nil }
        return result
    }

    /// Public BSD process start time also covers UI processes without LaunchServices launchDate.
    static func processStart(_ pid: pid_t) -> Date? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000)
    }

    @MainActor static func displays() -> [WindowGeometry.Display] {
        guard let primary = NSScreen.screens.first else { return [] }
        // Rectangle's StageUtil uses these system preference domains; no settings are written.
        let manager = UserDefaults(suiteName: "com.apple.WindowManager")
        let enabled = manager?.object(forKey: "GloballyEnabled") as? Bool == true
        let shown = manager?.object(forKey: "AutoHide") as? Bool == false
        let dock = UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation")
        let side = NativeWindowWorkArea.side(dockOrientation: dock,
            rightToLeft: Locale.current.language.characterDirection == .rightToLeft)
        return NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 else { return nil }
            return .init(id: id, frame: WindowGeometry.axFrame(screen.frame, primaryTop: primary.frame.maxY),
                         visibleFrame: WindowGeometry.axFrame(NativeWindowWorkArea.frame(screen.visibleFrame,
                             stageEnabled: enabled, stripShown: shown, side: side), primaryTop: primary.frame.maxY), scale: screen.backingScaleFactor)
        }
    }
}
