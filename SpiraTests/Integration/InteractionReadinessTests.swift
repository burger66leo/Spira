import XCTest

final class InteractionReadinessTests: XCTestCase {
    func testRouterResetReleasesAContactFromAReplacedDevice() {
        let config = SpiraConfiguration.demo.resolvedGestures(for: nil)
        let router = ContactRouter()
        _ = router.process(.init(deviceID: 1, time: 0, fingers: [Finger(id: 1, x: 0.5, y: 0.98)]), gestures: { config })
        router.reset()
        _ = router.process(.init(deviceID: 2, time: 1, fingers: [Finger(id: 2, x: 0.5, y: 0.98)]), gestures: { config })
        let result = router.process(.init(deviceID: 2, time: 1.01, fingers: [Finger(id: 2, x: 0.08, y: 0.98)]), gestures: { config })
        XCTAssertEqual(result.owner, .track)
    }

}
