import AppKit

// Locale-independent installation guidance: product wordmark and drag direction.
let size = NSSize(width: 600, height: 380)
let image = NSImage(size: size)
image.lockFocus()
NSColor(calibratedRed: 0.95, green: 0.96, blue: 0.97, alpha: 1).setFill()
NSRect(origin: .zero, size: size).fill()
let title = "Spira" as NSString
title.draw(at: NSPoint(x: 43, y: 295), withAttributes: [
    .font: NSFont.systemFont(ofSize: 34, weight: .semibold),
    .foregroundColor: NSColor(calibratedWhite: 0.16, alpha: 1)
])
NSColor(calibratedRed: 0.43, green: 0.47, blue: 0.70, alpha: 1).setStroke()
let arrow = NSBezierPath()
arrow.lineWidth = 3
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 260, y: 190))
arrow.line(to: NSPoint(x: 340, y: 190))
arrow.move(to: NSPoint(x: 328, y: 202))
arrow.line(to: NSPoint(x: 340, y: 190))
arrow.line(to: NSPoint(x: 328, y: 178))
arrow.stroke()
image.unlockFocus()
guard CommandLine.arguments.count == 2,
      let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Unable to render installation background")
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
