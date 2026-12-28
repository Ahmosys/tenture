import CoreGraphics

/// Size of the picker and of its grid, reduced to fit a small screen.
package struct PickerSize: Equatable, Sendable {
    /// Whole panel, in points.
    package let panel: CGSize
    /// Number of images per row.
    package let columns: Int
    /// Number of whole rows shown at once. At least 1, even when the panel is shorter than a row.
    package let rows: Int

    /// Fit as many images as possible in an area.
    ///
    /// The images keep their size: a narrow area gets fewer columns.
    ///
    /// - Parameters:
    ///   - area: Space available on the screen.
    ///   - largest: Size of the panel when there is enough space.
    ///   - cell: Size of an image with its name, without the spacing.
    ///   - spacing: Space between two images.
    ///   - margin: Space around the grid.
    ///   - bars: Height of what is above and below the grid.
    package init(fitting area: CGSize, largest: CGSize, cell: CGSize, spacing: CGFloat, margin: CGFloat, bars: CGFloat) {
        /// Count the cells that fit in a length. The last one needs no spacing after it.
        func count(_ length: CGFloat, _ cell: CGFloat) -> Int {
            max(1, Int((length - 2 * margin + spacing) / (cell + spacing)))
        }
        let height = min(area.height, largest.height)
        columns = count(min(area.width, largest.width), cell.width)
        rows = count(height - bars, cell.height)
        let width = CGFloat(columns) * (cell.width + spacing) - spacing + 2 * margin
        panel = CGSize(width: width, height: height)
    }

    /// Return where to scroll to show a whole row, moving as little as possible.
    ///
    /// - Parameters:
    ///   - row: Top and bottom of the row in the grid.
    ///   - offset: Current position: the part of the grid at the top of the scroll view.
    ///   - height: Height of the scroll view.
    ///   - top: Height of what covers the top of the scroll view.
    ///   - bottom: Height of what covers its bottom.
    package static func offset(showing row: ClosedRange<CGFloat>, from offset: CGFloat, height: CGFloat,
                               top: CGFloat, bottom: CGFloat) -> CGFloat {
        // When the row is too tall to fit, show its top.
        min(max(offset, row.upperBound + bottom - height), row.lowerBound - top)
    }
}
