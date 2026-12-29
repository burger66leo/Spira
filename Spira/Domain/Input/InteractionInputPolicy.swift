struct InteractionInputPolicy: Equatable {
    var suppress = false
    var pointerFrozen = false
    /// nil uses the general Dial preference; Track supplies its binding policy.
    var freezePointer: Bool?
}

/// The effective configuration is computed by the shared resolver, never by the event tap.
struct NativeRotationEligibility: Equatable {
    var global = false
    var applications: [String: Bool] = [:]
    func allows(_ bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        return applications[bundleIdentifier] ?? global
    }
}

/// Native rotate and raw-contact lifetimes are independent. Magnify never enters this model.
struct NativeRotationSequence {
    enum Phase { case began, changed, ended, cancelled, unspecified }
    private(set) var processID: Int32?
    private(set) var reserved = false
    private(set) var passing = false

    mutating func reset() { self = .init() }
    mutating func process(_ phase: Phase, processID: Int32, eligible: Bool) -> Bool {
        if self.processID != processID { reset() }
        if phase == .began {
            self.processID = processID
            reserved = eligible; passing = !eligible
        } else if self.processID == nil {
            // Never acquire an orphan update or a sequence already underway at enable/restart.
            self.processID = processID; passing = true
        }
        let drop = reserved
        if phase == .ended || phase == .cancelled { reset() }
        return drop
    }
}
