import Foundation

private struct NativeWireKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}
func checkNativeFields(_ decoder: Decoder, _ allowed: Set<String>) throws {
    let c = try decoder.container(keyedBy: NativeWireKey.self)
    if let key = c.allKeys.sorted(by: { $0.stringValue < $1.stringValue }).first(where: { !allowed.contains($0.stringValue) }) {
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath + [key], debugDescription: "Unsupported setting field."))
    }
    for key in c.allKeys where try c.decodeNil(forKey: key) {
        throw DecodingError.valueNotFound(Any.self, .init(codingPath: decoder.codingPath + [key], debugDescription: "Omit absent fields; null is not supported."))
    }
}
