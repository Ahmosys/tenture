import CoreGraphics
import Foundation

/// An edge that crosses an area from one side to the other, straight or wavy, and what it uncovers behind it.
///
/// Coordinates have their origin at the bottom left, like those of the layers.
package struct Sweep {
    /// Everything behind the edge, at its end position. It covers the whole area.
    package let path: CGPath
    /// Offset of `path` at the start, where it is entirely outside the area.
    package let start: CGSize

    /// Prepare an edge.
    ///
    /// - Parameters:
    ///   - area: Size of the area to cross.
    ///   - angle: Direction of the edge in degrees, clockwise: 0 goes right, and 90 goes down.
    ///   - isWavy: Whether the edge is a wave. Its size follows the shortest side of the area.
    package init(across area: CGSize, angle: Double, isWavy: Bool) {
        let radians = angle * .pi / 180, along = CGVector(dx: cos(radians), dy: -sin(radians))
        // Half of what the area covers, in the direction of the edge and across it.
        let reach = (abs(along.dx) * area.width + abs(along.dy) * area.height) / 2
        let side = (abs(along.dy) * area.width + abs(along.dx) * area.height) / 2
        let shortest = min(area.width, area.height)
        let height = isWavy ? shortest / 25 : 0, length = shortest / 3

        // Drawn as if the edge went right, around the center of the area, then turned.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -reach, y: -side))
        // Short enough segments for the wave to look smooth.
        let steps = isWavy ? Int((2 * side / length * 48).rounded(.up)) : 1
        for step in 0...steps {
            let y = -side + 2 * side * CGFloat(step) / CGFloat(steps)
            path.addLine(to: CGPoint(x: reach + height * (1 + sin(2 * .pi * y / length)), y: y))
        }
        path.addLine(to: CGPoint(x: -reach, y: side))
        path.closeSubpath()
        var turn = CGAffineTransform(a: along.dx, b: along.dy, c: -along.dy, d: along.dx,
                                     tx: area.width / 2, ty: area.height / 2)
        self.path = path.copy(using: &turn) ?? path
        let distance = 2 * (reach + height)
        start = CGSize(width: -along.dx * distance, height: -along.dy * distance)
    }
}
