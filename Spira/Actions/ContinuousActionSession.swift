import Foundation
import SpiraExtensionKit

/// A gesture owns only its own writes. An external change ends ownership, including rollback.
final class ContinuousActionSession {
    enum DeviceEvent { case readBegin, readEnd, writeBegin, writeEnd }
    typealias Observer = (DeviceEvent) -> Void
    enum Failure: Error, Equatable {
        case invalidInput, readUnavailable, writeFailed, ownershipLost, targetUnavailable, controlUnsupported, unsupportedAction
    }
    enum CancellationResult: Equatable {
        case unchanged, restored, skipped(Failure), failed(Failure)
    }
    private var cancellationResult: CancellationResult?
    private(set) var failure: Failure?

    struct ValueProvider {
        enum TargetDescription: Equatable { case display(isBuiltIn: Bool) }
        let targetDescription: TargetDescription?
        let supportsControl: () -> Bool
        let isAvailable: () -> Bool
        let read: () -> Float?
        let write: (Float) -> Bool
        init(targetDescription: TargetDescription? = nil,
             supportsControl: @escaping () -> Bool = { true }, isAvailable: @escaping () -> Bool = { true },
             read: @escaping () -> Float?, write: @escaping (Float) -> Bool) {
            self.isAvailable = isAvailable
            self.targetDescription = targetDescription; self.supportsControl = supportsControl
            self.read = read; self.write = write
        }
    }

    var targetDescription: ValueProvider.TargetDescription? { provider.targetDescription }
    let action: SpiraAction
    private let initial: Float
    private(set) var currentValue: Float
    private(set) var isActive = true
    private var rollbackAllowed = true
    private let provider: ValueProvider
    private let mapper: ContinuousValueMapper
    private static let ownershipTolerance: Float = 0.005

    static func start(action: SpiraAction, valueMapping: ExtensionValueMapping? = nil,
                      provider: ValueProvider, observe: Observer = { _ in }) -> Result<ContinuousActionSession, Failure> {
        switch action.configuration {
        case .volume, .brightness: break
        default: return .failure(.unsupportedAction)
        }
        guard provider.isAvailable() else { return .failure(.targetUnavailable) }
        guard provider.supportsControl() else { return .failure(.controlUnsupported) }
        observe(.readBegin)
        let readValue = provider.read()
        observe(.readEnd)
        guard let value = readValue, value.isFinite, (0...1).contains(value) else { return .failure(.readUnavailable) }
        guard let mapper = ContinuousValueMapper(initial: Double(value), mapping: valueMapping) else { return .failure(.invalidInput) }
        return .success(.init(action: action, initial: value, mapper: mapper, provider: provider))
    }

    private init(action: SpiraAction, initial: Float, mapper: ContinuousValueMapper, provider: ValueProvider) {
        self.action = action
        self.mapper = mapper
        self.provider = provider
        self.initial = initial
        currentValue = initial
    }

    @discardableResult
    func update(normalizedDelta: Double, valid: () -> Bool, observe: Observer = { _ in }) -> Bool {
        guard valid() else { isActive = false; return false }
        guard normalizedDelta.isFinite else {
            failure = .invalidInput
            isActive = false
            return false
        }
        guard retainsOwnership(observe: observe) else { return false }
        guard let output = mapper.update(normalizedDelta: normalizedDelta) else { return false }
        guard valid() else { isActive = false; return false }
        return apply(value: Float(output.value), observe: observe)
    }

    private func apply(value: Float, observe: Observer) -> Bool {
        guard abs(value - currentValue) > 0.000001 else { return true }
        observe(.writeBegin)
        let written = provider.write(value)
        observe(.writeEnd)
        guard written else {
            failure = .writeFailed
            isActive = false
            return false
        }
        currentValue = value
        return true
    }

    @discardableResult
    func cancel(observe: Observer = { _ in }) -> CancellationResult {
        if let cancellationResult { return cancellationResult }
        let result: CancellationResult
        if !rollbackAllowed {
            result = .skipped(failure ?? .ownershipLost)
        } else if let reason = ownershipFailure(observe: observe) {
            stopLosingOwnership(reason)
            result = .skipped(reason)
        } else if abs(initial - currentValue) <= 0.000001 {
            result = .unchanged
        } else {
            observe(.writeBegin)
            let written = provider.write(initial)
            observe(.writeEnd)
            if written { currentValue = initial; result = .restored }
            else { result = .failed(.writeFailed) }
        }
        isActive = false; rollbackAllowed = false
        cancellationResult = result
        return result
    }

    private func stopLosingOwnership(_ reason: Failure) {
        // Keep the first failure available for presentation, including during rollback.
        if failure == nil { failure = reason }
        isActive = false
        rollbackAllowed = false
    }

    private func retainsOwnership(observe: Observer) -> Bool {
        guard isActive else { return false }
        if let reason = ownershipFailure(observe: observe) {
            stopLosingOwnership(reason)
            return false
        }
        return true
    }

    private func ownershipFailure(observe: Observer) -> Failure? {
        guard provider.isAvailable() else { return .targetUnavailable }
        guard provider.supportsControl() else { return .controlUnsupported }
        observe(.readBegin)
        let readValue = provider.read()
        observe(.readEnd)
        guard let observed = readValue, observed.isFinite, (0...1).contains(observed) else { return .readUnavailable }
        guard abs(observed - currentValue) <= Self.ownershipTolerance else { return .ownershipLost }
        return nil
    }
}
