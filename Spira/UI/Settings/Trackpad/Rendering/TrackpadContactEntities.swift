import AppKit
import RealityKit

/// Soft contact feedback, reusing each finger's entities for its entire contact.
@MainActor final class TrackpadContactEntities {
    let root = Entity()
    private struct Contact {
        let entity: Entity
        var opacity: Float = 0
        var touching = true
    }
    private var contacts: [Int32: Contact] = [:]
    private let calibration = TrackpadSurfaceCalibration.magicTrackpad
    private var halo: MeshResource?
    private var core: MeshResource?
    private var style = TrackpadContactStyle.subtle
    private var confirmation: ModelEntity?
    private var confirmationOpacity: Float = 0
    private var confirmationTarget: Float = 0

    func update(_ snapshot: TrackpadObservationSnapshot?, dark: Bool, reduceMotion: Bool, style: TrackpadContactStyle = .subtle, confirmed: Bool = false, confirmationOpacity: Double = 0.4) throws {
        if self.style != style { clear(); self.style = style }
        let illustrated = style == .illustration
        guard let snapshot else { clear(); return }
        try updateConfirmation(confirmed, opacity: confirmationOpacity, reduceMotion: reduceMotion)
        let ids = Set(snapshot.fingers.map(\.id))
        for id in Array(contacts.keys) where !ids.contains(id) { contacts[id]?.touching = false }
        for finger in snapshot.fingers {
            if contacts[finger.id] == nil {
                let entity = Entity()
                let halo = self.halo ?? (illustrated
                    ? MeshResource.generateCylinder(height: 0.00015, radius: 0.0068)
                    : MeshResource.generateSphere(radius: 0.0046))
                let core = self.core ?? (illustrated
                    ? MeshResource.generateCylinder(height: 0.00015, radius: 0.0042)
                    : MeshResource.generateSphere(radius: 0.0028))
                self.halo = halo; self.core = core
                var outer = UnlitMaterial(color: SpiraColors.resolved(SpiraColors.trackpadTouch, dark: dark))
                outer.blending = .transparent(opacity: .init(floatLiteral: illustrated ? 0.22 : 0.14))
                var inner = UnlitMaterial(color: SpiraColors.resolved(illustrated ? SpiraColors.trackpadTouch : SpiraColors.trackpadTouchCore, dark: dark))
                inner.blending = illustrated ? .opaque : .transparent(opacity: .init(floatLiteral: 0.28))
                entity.addChild(ModelEntity(mesh: halo, materials: [outer]))
                let center = ModelEntity(mesh: core, materials: [inner])
                // Layer flat illustration marks above the halo instead of enclosing them in it.
                if illustrated { center.position.y = 0.0002 }
                entity.addChild(center)
                entity.orientation = simd_quatf(from: [0, 1, 0], to: calibration.normal)
                root.addChild(entity)
                let contact = Contact(entity: entity)
                contacts[finger.id] = contact
                apply(contact)
            }
            contacts[finger.id]?.touching = true
            contacts[finger.id]?.entity.position = calibration.point(CGPoint(x: finger.x, y: finger.y), lift: 0.0014)
        }
        if reduceMotion {
            for id in Array(contacts.keys) {
                guard var contact = contacts[id] else { continue }
                if !contact.touching { contact.entity.removeFromParent(); contacts[id] = nil }
                else { contact.opacity = 1; contacts[id] = contact; apply(contact) }
            }
        }
    }
    @discardableResult func advance(seconds: Double) -> Bool {
        let dt = Float(max(0, min(0.1, seconds)))
        var moving = false
        for id in Array(contacts.keys) {
            guard var contact = contacts[id] else { continue }
            contact.opacity = contact.touching ? min(1, contact.opacity + dt / 0.10) : max(0, contact.opacity - dt / 0.18)
            if !contact.touching && contact.opacity == 0 {
                contact.entity.removeFromParent(); contacts[id] = nil
            } else {
                apply(contact); contacts[id] = contact
                moving = moving || (contact.touching ? contact.opacity < 1 : contact.opacity > 0)
            }
        }
        if confirmationOpacity != confirmationTarget {
            let step = dt / 0.3
            confirmationOpacity = confirmationOpacity < confirmationTarget
                ? min(confirmationTarget, confirmationOpacity + step)
                : max(confirmationTarget, confirmationOpacity - step)
            confirmation?.components.set(OpacityComponent(opacity: confirmationOpacity))
            moving = moving || confirmationOpacity != confirmationTarget
        }
        return moving
    }

    private func updateConfirmation(_ confirmed: Bool, opacity: Double, reduceMotion: Bool) throws {
        confirmationTarget = confirmed ? Float(min(1, max(0, opacity))) : 0
        if confirmed, confirmation == nil {
            let configuration = NSImage.SymbolConfiguration(pointSize: 512, weight: .light)
                .applying(.init(paletteColors: [.white]))
            guard let image = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration),
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let texture = try TextureResource.generate(from: cgImage, options: .init(semantic: .color))
            var material = UnlitMaterial(color: SpiraColors.resolved(SpiraColors.successFill, dark: false))
            material.color.texture = .init(texture)
            material.blending = .transparent(opacity: .init(floatLiteral: 1))
            let stamp = ModelEntity(mesh: .generatePlane(width: 0.052, depth: 0.052), materials: [material])
            // Actual scene depth puts the stamp on the glass, underneath live contact entities.
            stamp.position = calibration.point(CGPoint(x: 0.5, y: 0.5), lift: 0.0007)
            stamp.orientation = simd_quatf(from: [0, 1, 0], to: calibration.normal)
            stamp.components.set(OpacityComponent(opacity: self.confirmationOpacity))
            root.addChild(stamp)
            confirmation = stamp
        }
        if reduceMotion {
            self.confirmationOpacity = confirmationTarget
            confirmation?.components.set(OpacityComponent(opacity: confirmationTarget))
        }
    }

    private func apply(_ contact: Contact) {
        contact.entity.components.set(OpacityComponent(opacity: contact.opacity))
        let size = 0.86 + 0.14 * contact.opacity
        contact.entity.scale = [size, size * 0.6, size]
    }
    func clear() {
        root.children.removeAll(); contacts.removeAll(); halo = nil; core = nil
        confirmation = nil; confirmationOpacity = 0; confirmationTarget = 0
    }
}
