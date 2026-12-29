import XCTest
import SwiftUI
import CoreGraphics
import SpiraExtensionKit

final class ActionSymbolTests: XCTestCase {
    func testNativeSymbolsRemainUnchangedAndFallbackExists() {
        for name in ["speaker.wave.2.fill", "sun.max.fill", "macwindow", "rectangle.split.3x1", ActionSymbolResolver.fallbackName] {
            XCTAssertTrue(ActionSymbolResolver.isAvailable(name))
            XCTAssertEqual(ActionSymbolResolver.displayName(for: name), name)
        }
    }
    func testMissingAndMalformedNamesUseFallbackWithoutRewritingSource() {
        for name in ["", " ", " speaker.wave.2.fill ", "spira.nonexistent.symbol"] {
            XCTAssertFalse(ActionSymbolResolver.isAvailable(name))
            XCTAssertEqual(ActionSymbolResolver.displayName(for: name), ActionSymbolResolver.fallbackName)
        }
        let action = SpiraAction(name: "Example", icon: "spira.nonexistent.symbol", configuration: .openURL("https://example.com"))
        XCTAssertEqual(ActionSymbolResolver.displayName(for: action.icon.symbolName!), ActionSymbolResolver.fallbackName)
        XCTAssertEqual(action.icon, "spira.nonexistent.symbol")
        XCTAssertTrue(action.isConfigured)
        XCTAssertTrue(action.isEnabled)
    }
}


extension ActionSymbolTests {
    private func icon(_ d: String, box: String = "0 0 24 24", rule: String = "nonzero", extra: String = "") throws -> ExtensionSVGIcon {
        try .init(source: "<svg xmlns='http://www.w3.org/2000/svg' viewBox='\(box)'><path fill-rule='\(rule)' d='\(d)'/>\(extra)</svg>")
    }
    private func pixels(_ icon: ExtensionSVGIcon, size: Int, white: Bool = false, decorated: Bool = false) -> [UInt8] {
        let width = size + 16
        var bytes = [UInt8](repeating: 0, count: width * width * 4)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: width, height: width, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            // Bitmap contexts start with upward Y; match Canvas's downward-Y context.
            context.translateBy(x: 0, y: CGFloat(width)); context.scaleBy(x: 1, y: -1)
            if decorated {
                context.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: width, height: width))
            }
            SpiraSVGGeometry(icon).draw(in: context, viewport: CGRect(x: 8,y: 8,width: size,height: size),
                foreground: CGColor(gray: white ? 1 : 0, alpha: 1))
        }
        return bytes
    }
    private func alpha(_ bytes: [UInt8], _ size: Int, _ x: Int, _ y: Int) -> UInt8 { bytes[((size + 16) * (y + 8) + x + 8) * 4 + 3] }

    func testSVGViewportContainsRawDecoratedAndFloatingInkAtActualSizes() throws {
        let inputs = [
            try icon("M-100 -100H100V100H-100Z"),
            try icon("M-100 0C100 -100 100 100 -100 24Z"),
            try icon("M-100 12A112 112 0 1 1 124 12A112 112 0 1 1 -100 12Z"),
            try icon("M-100 -100H100V100H-100Z", box:"-4 -6 24 24")
        ]
        for size in [16,24,32] {
            for input in inputs {
                for white in [false,true] {
                    for decorated in [false,true] {
                        let bytes = pixels(input,size:size,white:white,decorated:decorated), width = size + 16
                        for y in 0..<width { for x in 0..<width where x < 8 || y < 8 || x >= size + 8 || y >= size + 8 {
                            let pixel = Array(bytes[(y * width + x) * 4..<(y * width + x + 1) * 4])
                            if decorated { XCTAssertEqual(pixel,Array(bytes.prefix(4))); XCTAssertEqual(pixel[3],255) }
                            else { XCTAssertEqual(pixel,[0,0,0,0]) }
                        } }
                    }
                }
            }
        }
    }
    func testSVGDeclaredOriginOrientationImplicitClosureAndOutsideGeometry() throws {
        for size in [16,24,32] {
            let asymmetric = try icon("M10 20H22V32H10",box:"10 20 24 24")
            let data = pixels(asymmetric,size:size)
            XCTAssertEqual(alpha(data,size,2,2),255)
            XCTAssertEqual(alpha(data,size,size-2,size-2),0)
            XCTAssertEqual(alpha(data,size,2,size-2),0) // SVG Y grows down, no vertical mirroring
            let outside = pixels(try icon("M100 100h20v20h-20z"),size:size)
            XCTAssertTrue(outside.allSatisfy { $0 == 0 })
            let partial = pixels(try icon("M-10 -10H12V12H-10Z"),size:size)
            XCTAssertEqual(alpha(partial,size,2,2),255); XCTAssertEqual(alpha(partial,size,size-2,size-2),0)
        }
    }
    func testSVGSeparateOrderedFillsRetainTheirOwnRules() throws {
        let compound = "M2 2H22V22H2Z M7 7H17V17H7Z"
        for size in [16,24,32] {
            let hole = pixels(try icon(compound,rule:"evenodd"),size:size)
            let solid = pixels(try icon(compound),size:size)
            XCTAssertEqual(alpha(hole,size,size/2,size/2),0)
            XCTAssertEqual(alpha(solid,size,size/2,size/2),255)
            let fill = pixels(try icon(compound,rule:"evenodd",extra:"<path d='M10 10H14V14H10Z'/>"),size:size)
            XCTAssertEqual(alpha(fill,size,size/2,size/2),255)
        }
    }
    func testSVGNormalizedArcMatchesNativeEllipseAt16To32Points() throws {
        let circle = try icon("M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12Z")
        for size in [16,24,32] {
            let actual = pixels(circle,size:size)
            let width = size + 16
            var expected = [UInt8](repeating:0,count:width*width*4)
            expected.withUnsafeMutableBytes { raw in
                let context = CGContext(data:raw.baseAddress,width:width,height:width,bitsPerComponent:8,bytesPerRow:width*4,
                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.setFillColor(CGColor(gray:0,alpha:1))
                let inset = Double(size)/12
                context.fillEllipse(in:CGRect(x:8+inset,y:8+inset,width:Double(size)-2*inset,height:Double(size)-2*inset))
            }
            let errors = stride(from:3,to:actual.count,by:4).map { abs(Int(actual[$0])-Int(expected[$0])) }
            XCTAssertLessThanOrEqual(errors.max()!,3) // quarter-ellipse cubic approximation at actual display sizes
        }
    }
}

@MainActor extension ActionSymbolTests {
    func testEveryStateAndOverlappingFactsOverrideTheCompletePair() throws {
        let pair = try AppearancePalette(foreground: .init("#FFFFFF"), background: .init("#503080"))
        let normal = IconVisualStyle.decorated(.normal, palette: pair, neutral: .gray)
        XCTAssertEqual(normal.foreground, pair.foreground.swiftUIColor)
        XCTAssertEqual(normal.background, pair.background.swiftUIColor)
        for mask in 0..<16 {
            let error = mask & 8 != 0, disabled = mask & 4 != 0, waiting = mask & 2 != 0, selected = mask & 1 != 0
            let state = IconVisualState.resolve(error: error, enabled: !disabled, waiting: waiting, selected: selected)
            let ranks: [(Bool, IconVisualState)] = [(error,.error),(disabled,.disabled),(waiting,.waiting),(selected,.selected),(true,.normal)]
            XCTAssertEqual(state,ranks.first { $0.0 }!.1)
            let style = IconVisualStyle.decorated(state, palette: pair, neutral: .gray)
            let host = IconVisualStyle.decorated(state, palette: nil, neutral: .gray)
            if state != .normal {
                XCTAssertEqual(style.foreground,host.foreground); XCTAssertEqual(style.background,host.background)
                XCTAssertNotEqual(style.background,pair.background.swiftUIColor)
            }
            let floating = FloatingFeedbackStyle.iconStyle(state)
            XCTAssertEqual(floating.background,FloatingFeedbackStyle.controlTint)
            XCTAssertEqual(floating.glyphOpacity,(state == .waiting || state == .disabled) ? 0.45 : 1)
        }
        XCTAssertEqual(IconVisualStyle.decorated(.normal,palette:nil,neutral:.gray).foreground,SpiraColors.onNeutralContainer)
        XCTAssertEqual(FloatingFeedbackStyle.iconStyle(.normal).foreground,FloatingFeedbackStyle.primary)
        XCTAssertEqual(FloatingFeedbackStyle.iconStyle(.selected).foreground,FloatingFeedbackStyle.accent)
        XCTAssertEqual(FloatingFeedbackStyle.iconStyle(.waiting).foreground,FloatingFeedbackStyle.secondary)
        XCTAssertEqual(FloatingFeedbackStyle.iconStyle(.disabled).foreground,FloatingFeedbackStyle.secondary)
        XCTAssertEqual(FloatingFeedbackStyle.iconStyle(.error).foreground,Color(nsColor: SpiraColors.resolved(SpiraColors.dangerContent,dark:true)))
    }
    func testGeometryCostAdmissionAndActivePathReuseAfterForcedEviction() throws {
        let icon = try ExtensionSVGIcon(source: #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0H24Z"/></svg>"#)
        XCTAssertEqual(SVGIconGeometryCache.cost(icon),icon.source.utf8.count + 192)
        let tiny = SVGIconGeometryCache(maximumCost: 1)
        XCTAssertEqual(tiny.geometry(icon),icon); XCTAssertEqual(tiny.admissions,0)
        let cache = SVGIconGeometryCache()
        _ = cache.geometry(icon); _ = cache.geometry(icon); XCTAssertEqual(cache.admissions,1)
        cache.removeAll(); _ = cache.geometry(icon); XCTAssertEqual(cache.admissions,2)
        var active = PreparedIconGeometry(); active.prepare([.svg(icon),.svg(icon)])
        let path = try XCTUnwrap(active.value(for:.svg(icon))?.paths.first?.0)
        SVGIconGeometryCache.shared.removeAll()
        active.prepare([.svg(icon)])
        XCTAssertTrue(active.value(for:.svg(icon))?.paths.first?.0 === path)
        active.prepare([]); XCTAssertTrue(active.paths.isEmpty)
    }
}
