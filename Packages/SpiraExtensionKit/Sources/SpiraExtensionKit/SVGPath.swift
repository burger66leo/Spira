import Foundation

/// Transient, platform-independent SVG geometry. This is never a persisted format.
public struct SVGPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public enum SVGPathCommand: Equatable, Sendable {
    case move(SVGPoint)
    case line(SVGPoint)
    case quadratic(control: SVGPoint, end: SVGPoint)
    case cubic(control1: SVGPoint, control2: SVGPoint, end: SVGPoint)
    case close
}

/// One bounded parser is shared by admission and the native geometry adapter.
/// Arc segments approximate at most a quarter ellipse with a cubic Bézier.
struct SVGPathParser {
    let bytes: [UInt8]
    let path: String
    var offset = 0
    var commands: [SVGPathCommand] = []
    var remaining: Int
    var current = SVGPoint(x: 0, y: 0)
    var start = SVGPoint(x: 0, y: 0)
    var cubicControl: SVGPoint?
    var quadraticControl: SVGPoint?
    var firstArgument = true

    init(_ source: String, path: String, remaining: Int) {
        bytes = Array(source.utf8); self.path = path; self.remaining = remaining
    }

    func issue(_ message: String, code: String = "invalid_icon_geometry") -> ExtensionDiagnostic {
        .init(code: code, path: path, message: "\(message) (d byte \(offset)).")
    }
    mutating func whitespace() {
        while offset < bytes.count && [9, 10, 13, 32].contains(bytes[offset]) { offset += 1 }
    }
    mutating func separator() throws {
        whitespace()
        if offset < bytes.count && bytes[offset] == 44 {
            guard !firstArgument else { throw issue("Unexpected comma") }
            offset += 1; whitespace()
        }
        firstArgument = false
    }
    mutating func number() throws -> Double {
        try separator()
        let begin = offset
        if offset < bytes.count && [43, 45].contains(bytes[offset]) { offset += 1 }
        var digits = 0
        while offset < bytes.count && (48...57).contains(bytes[offset]) { offset += 1; digits += 1 }
        if offset < bytes.count && bytes[offset] == 46 {
            offset += 1
            while offset < bytes.count && (48...57).contains(bytes[offset]) { offset += 1; digits += 1 }
        }
        guard digits > 0 else { throw issue("Expected a number") }
        if offset < bytes.count && [69, 101].contains(bytes[offset]) {
            offset += 1
            if offset < bytes.count && [43, 45].contains(bytes[offset]) { offset += 1 }
            let exponent = offset
            while offset < bytes.count && (48...57).contains(bytes[offset]) { offset += 1 }
            guard offset > exponent else { throw issue("Incomplete exponent") }
        }
        guard let value = Double(String(decoding: bytes[begin..<offset], as: UTF8.self)),
              value.isFinite, abs(value) <= 1_000_000 else { throw issue("Number exceeds geometry bounds") }
        return value
    }
    mutating func flag() throws -> Bool {
        try separator()
        guard offset < bytes.count, bytes[offset] == 48 || bytes[offset] == 49 else { throw issue("Arc flags must be 0 or 1") }
        let value = bytes[offset] == 49; offset += 1; return value
    }
    func checked(_ point: SVGPoint) throws -> SVGPoint {
        guard point.x.isFinite, point.y.isFinite, abs(point.x) <= 1_000_000, abs(point.y) <= 1_000_000 else {
            throw issue("Derived coordinate exceeds geometry bounds")
        }
        return point
    }
    mutating func point(relative: Bool) throws -> SVGPoint {
        let x = try number(), y = try number()
        return try checked(.init(x: x + (relative ? current.x : 0), y: y + (relative ? current.y : 0)))
    }
    func reflected(_ control: SVGPoint?) throws -> SVGPoint {
        try checked(.init(x: 2 * current.x - (control?.x ?? current.x), y: 2 * current.y - (control?.y ?? current.y)))
    }
    mutating func append(_ command: SVGPathCommand) throws {
        guard remaining > 0 else { throw issue("Expanded operation limit exceeded", code: "icon_complexity_exceeded") }
        remaining -= 1; commands.append(command)
    }
    mutating func parse() throws -> [SVGPathCommand] {
        var command: UInt8?
        whitespace()
        while offset < bytes.count {
            let byte = bytes[offset]
            if (65...90).contains(byte) || (97...122).contains(byte) {
                command = byte; offset += 1; firstArgument = true
            } else if command == nil { throw issue("Expected a path command") }
            guard let value = command else { throw issue("Missing command") }
            let upper = value >= 97 ? value - 32 : value
            let relative = value >= 97
            guard !commands.isEmpty || upper == 77 else { throw issue("Path must begin with moveto") }
            let oldCubic = cubicControl, oldQuadratic = quadraticControl
            cubicControl = nil; quadraticControl = nil
            switch upper {
            case 77, 76:
                let end = try point(relative: relative)
                try append(upper == 77 ? .move(end) : .line(end)); current = end
                if upper == 77 { start = end; command = relative ? 108 : 76 }
            case 72:
                let x = try number()
                current = try checked(.init(x: x + (relative ? current.x : 0), y: current.y)); try append(.line(current))
            case 86:
                let y = try number()
                current = try checked(.init(x: current.x, y: y + (relative ? current.y : 0))); try append(.line(current))
            case 67, 83:
                let a = try upper == 67 ? point(relative: relative) : reflected(oldCubic)
                let b = try point(relative: relative), end = try point(relative: relative)
                try append(.cubic(control1: a, control2: b, end: end)); cubicControl = b; current = end
            case 81, 84:
                let control = try upper == 81 ? point(relative: relative) : reflected(oldQuadratic)
                let end = try point(relative: relative)
                try append(.quadratic(control: control, end: end)); quadraticControl = control; current = end
            case 65:
                let rx = try number(), ry = try number(), rotation = try number()
                let large = try flag(), sweep = try flag(), end = try point(relative: relative)
                try arc(rx: abs(rx), ry: abs(ry), rotation: rotation, large: large, sweep: sweep, end: end)
                current = end
            case 90:
                try append(.close); current = start; command = nil
            default: throw issue("Unsupported path command", code: "unsupported_icon_svg")
            }
            whitespace()
        }
        guard !commands.isEmpty else { throw issue("Empty path") }
        return commands
    }

    private mutating func arc(rx initialRX: Double, ry initialRY: Double, rotation: Double, large: Bool, sweep: Bool, end: SVGPoint) throws {
        // An identical endpoint has no ink; retain one operation for budget accounting.
        if current == end || initialRX == 0 || initialRY == 0 { try append(.line(end)); return }
        let phi = rotation.truncatingRemainder(dividingBy: 360) * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (current.x - end.x) / 2, dy = (current.y - end.y) / 2
        let x = cosPhi * dx + sinPhi * dy, y = -sinPhi * dx + cosPhi * dy
        var rx = initialRX, ry = initialRY
        let correction = hypot(x / rx, y / ry)
        guard correction.isFinite else { throw issue("Arc radius correction overflow") }
        if correction > 1 { rx *= correction; ry *= correction }
        guard rx.isFinite, ry.isFinite, rx <= 1_000_000, ry <= 1_000_000 else { throw issue("Derived radius exceeds geometry bounds") }
        let nx = x / rx, ny = y / ry, squared = nx * nx + ny * ny
        guard squared > 0, squared.isFinite else { throw issue("Arc center is not finite") }
        let factor = (large == sweep ? -1.0 : 1.0) * sqrt(max(0, (1 - squared) / squared))
        let cx = factor * rx * ny, cy = -factor * ry * nx
        let center = try checked(.init(x: cosPhi * cx - sinPhi * cy + (current.x + end.x) / 2,
                                       y: sinPhi * cx + cosPhi * cy + (current.y + end.y) / 2))
        let ux = (x - cx) / rx, uy = (y - cy) / ry
        let vx = (-x - cx) / rx, vy = (-y - cy) / ry
        let angle = atan2(uy, ux)
        var delta = atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        if !sweep && delta > 0 { delta -= 2 * .pi }
        if sweep && delta < 0 { delta += 2 * .pi }
        let count = max(1, Int(ceil(abs(delta) / (.pi / 2))))
        let step = delta / Double(count)
        func transformed(_ x: Double, _ y: Double) throws -> SVGPoint {
            try checked(.init(x: center.x + cosPhi * rx * x - sinPhi * ry * y,
                              y: center.y + sinPhi * rx * x + cosPhi * ry * y))
        }
        for index in 0..<count {
            let a = angle + Double(index) * step, b = a + step
            let alpha = 4.0 / 3.0 * tan(step / 4)
            let control1 = try transformed(cos(a) - alpha * sin(a), sin(a) + alpha * cos(a))
            let control2 = try transformed(cos(b) + alpha * sin(b), sin(b) - alpha * cos(b))
            let endpoint = try index == count - 1 ? end : transformed(cos(b), sin(b))
            try append(.cubic(control1: control1, control2: control2, end: endpoint))
        }
    }
}
