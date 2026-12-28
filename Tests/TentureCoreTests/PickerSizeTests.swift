import CoreGraphics
import Testing
@testable import TentureCore

struct PickerSizeTests {
    private func size(_ width: CGFloat, _ height: CGFloat) -> PickerSize {
        PickerSize(fitting: CGSize(width: width, height: height), largest: CGSize(width: 1040, height: 700),
                   cell: CGSize(width: 236, height: 169), spacing: 16, margin: 24, bars: 101)
    }

    @Test func `keeps its full size on a large screen`() {
        let size = size(2560, 1400)
        #expect(size.panel == CGSize(width: 1040, height: 700))
        #expect(size.columns == 4)
        #expect(size.rows == 3)
        #expect(self.size(1040, 700) == size)
    }

    @Test(arguments: [(1039, 700, 3, 3), (992, 530, 3, 2), (768, 400, 2, 1), (500, 300, 1, 1)])
    func `shows fewer images on a small screen`(width: Int, height: Int, columns: Int, rows: Int) {
        let size = size(CGFloat(width), CGFloat(height))
        #expect(size.columns == columns)
        #expect(size.rows == rows)
        #expect(size.panel.width <= CGFloat(width))
        #expect(size.panel.height == CGFloat(height))
    }

    // 700 points high, with 60 covered at each end.
    @Test(arguments: [(200, 385, 100, 100), (571, 756, 0, 116), (700, 885, 0, 245), (16, 201, 300, -44),
                      (940, 1125, 300, 485)])
    func `scrolls just enough to show a row between the bars`(top: Int, bottom: Int, offset: Int, expected: Int) {
        let result = PickerSize.offset(showing: CGFloat(top)...CGFloat(bottom), from: CGFloat(offset), height: 700,
                                       top: 60, bottom: 60)
        #expect(result == CGFloat(expected))
    }

    @Test func `shows the top of a row that is too tall`() {
        #expect(PickerSize.offset(showing: 200...385, from: 0, height: 200, top: 60, bottom: 60) == 140)
    }
}
