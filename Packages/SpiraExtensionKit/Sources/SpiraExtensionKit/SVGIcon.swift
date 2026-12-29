import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public enum SVGFillRule: String, Equatable, Sendable { case nonzero, evenodd }
public struct SVGViewBox: Equatable, Sendable {
    public let minX: Double
    public let minY: Double
    public let side: Double
}
public struct SVGIconPath: Equatable, Sendable {
    public let commands: [SVGPathCommand]
    public let fillRule: SVGFillRule
}

/// A validated outlined SVG. Raw source is retained exactly; geometry is derived once.
/// The package icon union and native rendering share this validated representation.
public struct ExtensionSVGIcon: Equatable, Sendable, Codable {
    public static let maximumBytes = 128 * 1024
    public static let maximumPaths = 64
    public static let maximumOperations = 4096
    public let source: String
    public let viewBox: SVGViewBox
    public let paths: [SVGIconPath]

    public init(source: String, path: String = "icon") throws {
        guard source.utf8.count <= Self.maximumBytes else {
            throw ExtensionDiagnostic(code: "icon_too_large", path: path, message: "SVG source exceeds 128 KiB (XML line 1 column 1).")
        }
        if let declaration = source.range(of: #"^\uFEFF?<\?xml\s[^?]*\?>"#, options: .regularExpression),
           let encoding = source[declaration].range(of: #"encoding\s*=\s*["'][^"']+["']"#, options: .regularExpression) {
            let text = String(source[encoding]).lowercased()
            guard text.range(of: #"["']utf-8["']$"#, options: .regularExpression) != nil else {
                throw ExtensionDiagnostic(code: "invalid_icon_svg", path: path, message: "Only UTF-8 XML is supported (XML line 1 column 1).")
            }
        }
        let delegate = SVGDocumentParser(path: path)
        let parser = XMLParser(data: Data(source.utf8))
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = delegate
        // Fail closed before XMLParser sees declarations/entities. Comments are inert.
        // XMLParser never receives a resolver, URL or file handle.
        var scanner = source.startIndex
        while scanner < source.endIndex {
            if source[scanner...].hasPrefix("<!--") {
                guard let end = source[scanner...].range(of: "-->") else { break }
                scanner = end.upperBound
            } else {
                if source[scanner...].hasPrefix("<!") || source[scanner] == "&" {
                    throw ExtensionDiagnostic(code: "unsupported_icon_svg", path: path, message: "Declarations, CDATA and entities are unsupported (XML line \(source[..<scanner].filter { $0 == "\n" }.count + 1)).")
                }
                scanner = source.index(after: scanner)
            }
        }
        let success = parser.parse()
        if let issue = delegate.failure { throw issue }
        guard success, let box = delegate.viewBox, delegate.finished, !delegate.paths.isEmpty else {
            throw ExtensionDiagnostic(code: "invalid_icon_svg", path: path,
                message: "A complete SVG with paths is required (XML line \(parser.lineNumber) column \(parser.columnNumber)).")
        }
        self.source = source; viewBox = box; paths = delegate.paths
    }

    private enum CodingKeys: String, CodingKey { case type, source }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["type", "source"])
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(String.self, forKey: .type) == "svg" else {
            throw ExtensionDiagnostic(code: "unsupported_icon_type", path: wirePath(decoder.codingPath), message: "Expected an SVG icon.")
        }
        try self.init(source: container.decode(String.self, forKey: .source), path: wirePath(decoder.codingPath))
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode("svg", forKey: .type); try container.encode(source, forKey: .source)
    }
}

private final class SVGDocumentParser: NSObject, XMLParserDelegate {
    let path: String
    var failure: ExtensionDiagnostic?
    var viewBox: SVGViewBox?
    var paths: [SVGIconPath] = []
    var depth = 0
    var finished = false
    var rootRule: SVGFillRule = .nonzero
    var remaining = ExtensionSVGIcon.maximumOperations
    init(path: String) { self.path = path }

    func reject(_ parser: XMLParser, _ message: String, code: String = "unsupported_icon_svg") {
        if failure == nil {
            failure = .init(code: code, path: path, message: "\(message) (XML line \(parser.lineNumber) column \(parser.columnNumber)).")
        }
        parser.abortParsing()
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        guard failure == nil else { return }
        let isRoot = depth == 0 && !finished
        let allowed: Set<String> = isRoot ? ["xmlns", "viewBox", "width", "height", "fill", "stroke", "fill-rule"] : ["d", "fill", "stroke", "fill-rule"]
        guard (isRoot && elementName == "svg") || (depth == 1 && elementName == "path"),
              Set(attributes.keys).isSubset(of: allowed) else { reject(parser, "Only a root svg and direct path elements with supported attributes are allowed"); return }
        if let fill = attributes["fill"], fill != "currentColor" && fill != "#000000" { reject(parser, "Unsupported fill"); return }
        if let stroke = attributes["stroke"], stroke != "none" { reject(parser, "Expand strokes to filled paths"); return }
        if let rule = attributes["fill-rule"], SVGFillRule(rawValue: rule) == nil { reject(parser, "Unsupported fill rule"); return }
        if isRoot {
            guard attributes["xmlns"] == "http://www.w3.org/2000/svg", let rawBox = attributes["viewBox"] else { reject(parser, "SVG namespace and viewBox are required"); return }
            do {
                var numbers = SVGPathParser(rawBox, path: path, remaining: 4)
                let x = try numbers.number(), y = try numbers.number(), width = try numbers.number(), height = try numbers.number()
                numbers.whitespace()
                guard numbers.offset == numbers.bytes.count, abs(x) <= 4096, abs(y) <= 4096,
                      width == height, (1...4096).contains(width) else { reject(parser, "Expected a bounded square viewBox", code: "invalid_icon_geometry"); return }
                if attributes["width"] != nil || attributes["height"] != nil {
                    for key in ["width", "height"] {
                        guard let text = attributes[key] else { reject(parser, "Width and height must occur together"); return }
                        var value = SVGPathParser(text, path: path, remaining: 1)
                        let dimension = try value.number(); value.whitespace()
                        guard value.offset == value.bytes.count, dimension == width else { reject(parser, "Dimensions must equal the viewBox side", code: "invalid_icon_geometry"); return }
                    }
                }
                viewBox = .init(minX: x, minY: y, side: width)
                rootRule = attributes["fill-rule"].flatMap(SVGFillRule.init(rawValue:)) ?? .nonzero
            } catch let issue as ExtensionDiagnostic { reject(parser, issue.message, code: issue.code); return }
            catch { reject(parser, "Invalid viewBox", code: "invalid_icon_geometry"); return }
        } else {
            guard paths.count < ExtensionSVGIcon.maximumPaths else { reject(parser, "Path count exceeds 64", code: "icon_complexity_exceeded"); return }
            guard let data = attributes["d"] else { reject(parser, "Path data is required", code: "invalid_icon_geometry"); return }
            do {
                var geometry = SVGPathParser(data, path: path, remaining: remaining)
                let commands = try geometry.parse(); remaining = geometry.remaining
                paths.append(.init(commands: commands, fillRule: attributes["fill-rule"].flatMap(SVGFillRule.init(rawValue:)) ?? rootRule))
            } catch let issue as ExtensionDiagnostic { failure = issue; parser.abortParsing(); return }
            catch { reject(parser, "Invalid path", code: "invalid_icon_geometry"); return }
        }
        depth += 1
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        depth -= 1; if depth == 0 { finished = true }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if !string.utf8.allSatisfy({ [9, 10, 13, 32].contains($0) }) { reject(parser, "Text is unsupported") }
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { reject(parser, "CDATA is unsupported") }
    func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) { reject(parser, "Processing instructions are unsupported") }
}
