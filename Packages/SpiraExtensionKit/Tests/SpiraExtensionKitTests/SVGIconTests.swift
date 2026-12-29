import Foundation
import XCTest
import SpiraExtensionKit

final class SVGIconTests: XCTestCase {
    private func svg(_ body: String = "<path d='M0 0L10 0L10 10Z'/>", attributes: String = "viewBox='0 0 24 24'") -> String {
        "<svg xmlns='http://www.w3.org/2000/svg' \(attributes)>\(body)</svg>"
    }
    private func reject(_ source: String, code: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try ExtensionSVGIcon(source: source, path: "package.icon"),file:file,line:line) { error in
            guard let issue = error as? ExtensionDiagnostic else { return XCTFail("Expected diagnostic: \(error)",file:file,line:line) }
            XCTAssertEqual(issue.path,"package.icon",file:file,line:line)
            XCTAssertTrue(issue.message.contains("XML line") || issue.message.contains("d byte"),file:file,line:line)
            if let code { XCTAssertEqual(issue.code,code,file:file,line:line) }
        }
    }
    func testRepresentativePreparedAuthorExports() throws {
        // Read-only Spira vector layer; original path coordinates retained exactly.
        let custom = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" fill-rule="evenodd"><path d="M768.971,514.326C791.856,469.422 802.6,433.289 838.603,417.188C896.287,391.391 944.477,459.28 942.725,526.81C939.788,640.005 895.118,748.129 788.743,817.691C682.368,887.252 590.925,902.481 483.63,879.634C376.334,856.787 318.702,792.101 278.396,724.647C251.69,679.954 238.805,634.877 232.956,596.874L233.069,596.822C233.143,596.808 233.189,596.79 233.203,596.772C233.213,596.76 233.167,596.778 233.069,596.822C233.035,596.829 232.996,596.835 232.951,596.841C227.697,562.684 228.127,534.245 229.314,516.942C229.653,516.105 230,515.263 230.354,514.416C230.621,552.317 246.322,648.965 393.266,689.257C404.24,692.266 414.936,694.766 425.371,696.777C545.502,719.93 630.967,678.277 706.252,602.53C737.006,571.587 755.19,541.367 768.971,514.326Z"/></svg>"#
        // Affinity SVG (for export), outlined two-pane icon; metadata/style removed.
        let panes = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M2,4L10,4L11,5L11,20L2,20L2,4Z" fill-rule="nonzero"/><path d="M13,4L21,4L22,5L22,20L13,20L13,4Z" fill-rule="nonzero"/></svg>"#
        XCTAssertEqual(try ExtensionSVGIcon(source: custom).paths.count, 1)
        XCTAssertEqual(try ExtensionSVGIcon(source: panes).paths.count, 2)
        XCTAssertEqual(try ExtensionSVGIcon(source: custom).paths[0].commands.first, .move(.init(x: 768.971, y: 514.326)))
    }
    func testSourceRoundTripAndTransientGeometryWithInheritedPerPathRules() throws {
        let source = "<?xml version='1.0' encoding='UTF-8'?>\n" + svg("<!-- author -->\n<path d='M0 0h24v24z'/><path fill-rule='nonzero' d='M1 2q2 3 4 5'/>", attributes:"viewBox='-2 -3 24 24' width='24' height='24' fill='currentColor' stroke='none' fill-rule='evenodd'")
        let value = try ExtensionSVGIcon(source:source)
        XCTAssertEqual(value.source,source); XCTAssertEqual(value.viewBox.minX,-2); XCTAssertEqual(value.viewBox.minY,-3)
        XCTAssertEqual(value.paths.map(\.fillRule),[.evenodd,.nonzero])
        let data = try JSONEncoder().encode(value)
        XCTAssertEqual(Set((try JSONSerialization.jsonObject(with:data) as! [String:Any]).keys),["type","source"])
        XCTAssertEqual(try JSONDecoder().decode(ExtensionSVGIcon.self,from:data),value)
        XCTAssertNoThrow(try ExtensionSVGIcon(source:svg(attributes:"viewBox='4096 -4096 4096 4096' fill='#000000'")))
        XCTAssertNoThrow(try ExtensionSVGIcon(source:svg(attributes:"viewBox='0 0 1 1'")))
    }
    func testStrictWireFieldsAndCurrentPackageSVGAdmission() throws {
        for json in ["{}", "{\"type\":\"svg\",\"source\":null}", "{\"type\":\"svg\",\"source\":\"\",\"extra\":1}", "{\"type\":\"png\",\"source\":\"\"}"] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionSVGIcon.self,from:Data(json.utf8)))
        }
        let encoded = try JSONEncoder().encode(ExtensionSVGIcon(source:svg()))
        XCTAssertEqual(try JSONDecoder().decode(ExtensionIcon.self,from:encoded), .svg(try ExtensionSVGIcon(source:svg())))
    }
    func testXMLSubsetRejectsUnsupportedStructureAttributesAndPaints() {
        for source in ["<svg viewBox='0 0 24 24'><path d='M0 0'/></svg>",svg(""),svg("hello"),svg("\u{00a0}"),svg("<g><path d='M0 0'/></g>"),svg("<path d='M0 0'><path d='M0 0'/></path>"),svg("<rect width='1' height='1'/>"),svg("<image href='file:///etc/passwd'/>"),svg("<script/>"),svg("<path xmlns='foreign' d='M0 0'/>"),svg("<x:path d='M0 0'/>"),svg("<path d='M0 0' id='x'/>"),svg("<path d='M0 0' transform='scale(2)'/>"),svg("<path d='M0 0' fill='red'/>"),svg("<path d='M0 0' stroke='currentColor'/>"),svg("<path d='M0 0' opacity='1'/>"),svg("<path d='M0 0' fill-rule='other'/>"),svg("<path/>"),svg(attributes:"viewBox='0 0 24 24' style='fill:black'"),svg(attributes:"viewBox='0 0 24 24' xmlns:xlink='http://www.w3.org/1999/xlink'")] {
            reject(source)
        }
    }
    func testNoDeclarationsEntitiesProcessingInstructionsOrCDATAReachResolution() {
        for source in ["<!DOCTYPE svg SYSTEM 'file:///etc/passwd'>"+svg(), "<!DOCTYPE svg [<!ENTITY x SYSTEM 'https://example.invalid/icon'>]>"+svg("&x;"), "<?author data?>"+svg(), svg("<?author data?>"),svg("<![CDATA[M0 0]]>"),svg("&#32;"),svg("&amp;"),svg()+"<?xml version='1.0'?>", "<?xml version='1.0' encoding='ISO-8859-1'?>"+svg()] {
            reject(source)
        }
        // Dangerous-looking bytes in an inert comment do not enable declarations.
        XCTAssertNoThrow(try ExtensionSVGIcon(source:svg("<!-- <!DOCTYPE example> &entity; --> <path d='M0 0'/>")))
    }
    func testMalformedXMLAndBoundedViewBoxAndUnitlessDimensions() {
        for source in [svg()+"<svg/>","<svg>",svg().replacingOccurrences(of:"</svg>",with:"</path>"),svg("<path d='M0 0' d='M1 1'/>"),svg("\u{0}"),svg(attributes:"viewBox='0 0 24 25'"),svg(attributes:"viewBox='4097 0 24 24'"),svg(attributes:"viewBox='0 -4097 24 24'"),svg(attributes:"viewBox='0 0 0 0'"),svg(attributes:"viewBox='0 0 4097 4097'"),svg(attributes:"viewBox='0 0 24 24 0'"),svg(attributes:"viewBox='0 0 NaN 24'"),svg(attributes:"viewBox='0 0 24 24' width='24'"),svg(attributes:"viewBox='0 0 24 24' width='24px' height='24px'"),svg(attributes:"viewBox='0 0 24 24' width='12' height='12'")] {
            reject(source)
        }
    }
    func testExactAndOneOverUTF8PathAndGlobalExpandedOperationBudgets() throws {
        let base = svg("<!-- -->"+"<path d='M0 0'/>")
        let exact = base.replacingOccurrences(of:"<!-- -->",with:"<!--"+String(repeating:"x",count:ExtensionSVGIcon.maximumBytes-base.utf8.count+1)+"-->")
        XCTAssertEqual(exact.utf8.count,ExtensionSVGIcon.maximumBytes)
        XCTAssertNoThrow(try ExtensionSVGIcon(source:exact))
        reject(exact+" ",code:"icon_too_large")
        reject(exact+"é",code:"icon_too_large")
        XCTAssertNoThrow(try ExtensionSVGIcon(source:svg(String(repeating:"<path d='M0 0'/>",count:64))))
        reject(svg(String(repeating:"<path d='M0 0'/>",count:65)),code:"icon_complexity_exceeded")
        let a = "<path d='M0 0"+String(repeating:" 1 1",count:2047)+"'/>"
        XCTAssertNoThrow(try ExtensionSVGIcon(source:svg(a+a)))
        reject(svg(a+a+"<path d='M0 0'/>"),code:"icon_complexity_exceeded")
        XCTAssertNoThrow(try ExtensionSVGIcon(source:svg("<path d='M-100 -100C100 0 0 100 100 100A100 100 0 1 1 -100 -100Z'/>"))) // overshoot is legal
    }
}
