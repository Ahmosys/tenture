import CoreGraphics
import Testing
@testable import TentureCore

struct SweepTests {
    private let area = CGSize(width: 1600, height: 900)
    /// Points of the whole area, a little inside its borders.
    private var points: [CGPoint] {
        stride(from: 0.001, through: 0.999, by: 0.0499).flatMap { x in
            stride(from: 0.001, through: 0.999, by: 0.0499).map { CGPoint(x: x * area.width, y: $0 * area.height) }
        }
    }

    /// Return the points that are uncovered at a moment, from 0 to 1.
    private func uncovered(_ sweep: Sweep, at progress: Double) -> [CGPoint] {
        points.filter {
            sweep.path.contains(CGPoint(x: $0.x - sweep.start.width * (1 - progress),
                                        y: $0.y - sweep.start.height * (1 - progress)))
        }
    }

    @Test(arguments: [0, 30, 45, 90, 135, 180, 270, 300.5, 360], [false, true])
    func `an edge starts outside the area and ends past it`(angle: Double, isWavy: Bool) {
        let sweep = Sweep(across: area, angle: angle, isWavy: isWavy)
        #expect(uncovered(sweep, at: 0).isEmpty)
        #expect(uncovered(sweep, at: 1).count == points.count)
        let half = uncovered(sweep, at: 0.5).count
        #expect(half > points.count * 2 / 5 && half < points.count * 3 / 5)
    }

    @Test func `the angle turns clockwise from the right`() {
        let left = CGPoint(x: 10, y: 450), right = CGPoint(x: 1590, y: 450)
        let top = CGPoint(x: 800, y: 890), bottom = CGPoint(x: 800, y: 10)
        for (angle, first, last) in [(0.0, left, right), (90, top, bottom), (180, right, left), (270, bottom, top)] {
            let sweep = Sweep(across: area, angle: angle, isWavy: false)
            /// Whether a point is uncovered halfway.
            func isUncovered(_ point: CGPoint) -> Bool {
                sweep.path.contains(CGPoint(x: point.x - sweep.start.width / 2, y: point.y - sweep.start.height / 2))
            }
            #expect(isUncovered(first) && !isUncovered(last), "\(angle)")
        }
    }

    @Test func `only a wave has an uneven edge`() {
        for isWavy in [false, true] {
            let sweep = Sweep(across: area, angle: 0, isWavy: isWavy)
            let widths = stride(from: 5.0, to: area.height, by: 10).map { y in
                stride(from: 0.5, to: area.width, by: 1).filter {
                    sweep.path.contains(CGPoint(x: $0 - sweep.start.width / 2, y: y))
                }.count
            }
            #expect((widths.max()! - widths.min()! > 50) == isWavy)
        }
    }
}
