import SwiftUI

// Torn-paper bottom edge for thermal receipts. The path is straight on three
// sides and zigzags along the bottom.
struct ZigzagEdgeShape: Shape {
    var teeth: Int = 24
    var depth: CGFloat = 5

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: w, y: 0))
        path.addLine(to: CGPoint(x: w, y: h))

        let step = w / CGFloat(teeth)
        for i in 1...teeth {
            let x = w - CGFloat(i) * step
            let y = (i % 2 == 1) ? h - depth : h
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.closeSubpath()
        return path
    }
}
