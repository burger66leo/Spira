#if DEBUG
import SwiftUI

/// High-frequency details and colored objects for inspecting glass in Canvas only.
struct GesturePreviewBackdrop: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                SpiraColors.canvas
                Canvas { context, size in
                    var grid = Path()
                    for x in stride(from: CGFloat(0), through: size.width, by: 24) {
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for y in stride(from: CGFloat(0), through: size.height, by: 24) {
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    context.stroke(grid, with: .color(SpiraColors.contentSecondary.opacity(0.15)), lineWidth: 1)
                }
                RoundedRectangle(cornerRadius: 24)
                    .fill(LinearGradient(colors: [.blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: geometry.size.width * 0.42, height: geometry.size.height * 0.32)
                    .rotationEffect(.degrees(-12))
                    .position(x: geometry.size.width * 0.3, y: geometry.size.height * 0.34)
                Circle().fill(.orange.opacity(0.7))
                    .frame(width: geometry.size.width * 0.32)
                    .position(x: geometry.size.width * 0.72, y: geometry.size.height * 0.62)
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(0..<8) { row in
                        HStack(spacing: 16) {
                            Image(systemName: row.isMultiple(of: 2) ? "doc.text" : "photo")
                            Text(verbatim: "Spira · \(row + 1)  ABCDEFG  0123456789")
                                .font(.system(size: 14, weight: .medium, design: .monospaced))
                            Spacer(minLength: 0)
                        }
                    }
                }
                .foregroundStyle(SpiraColors.contentPrimary)
                .padding(28)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#endif
