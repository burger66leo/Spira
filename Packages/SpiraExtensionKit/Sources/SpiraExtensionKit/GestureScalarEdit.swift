import Foundation

extension GestureControlTarget {
    public var hasEditPayload: Bool {
        parameters != nil || valueMapping != nil || trigger != nil || presentation != nil
    }
}
