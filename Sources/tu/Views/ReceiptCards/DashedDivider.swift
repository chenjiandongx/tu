import SwiftUI

// Receipt-aesthetic horizontal rule. Drawn via Canvas so the dash pattern
// stays crisp at any export scale.
struct DashedDivider: View {
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            ctx.stroke(path, with: .color(color),
                       style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        .frame(height: 1)
        .padding(.vertical, 2)
    }
}
