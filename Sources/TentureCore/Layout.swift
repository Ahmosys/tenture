import CoreGraphics

/// How an image that does not have the shape of the screen is adapted to it.
package enum Scaling: String, CaseIterable, Codable, Sendable {
    /// Cover the screen and cut what goes past the edges.
    case fill
    /// Show the whole image, with bars of the background color.
    case fit
    /// Cover the screen by changing the proportions of the image.
    case stretch
}

/// Part of the image that stays visible when `Scaling.fill` cuts it.
package enum Anchor: String, CaseIterable, Codable, Sendable {
    case center, top, bottom, left, right
    case topLeft = "top-left", topRight = "top-right", bottomLeft = "bottom-left", bottomRight = "bottom-right"

    /// Share of the cut taken from the left and from the bottom, from 0 to 1.
    var cut: (left: CGFloat, bottom: CGFloat) {
        let left: CGFloat = switch self {
        case .left, .topLeft, .bottomLeft: 0
        case .center, .top, .bottom: 0.5
        case .right, .topRight, .bottomRight: 1
        }
        let bottom: CGFloat = switch self {
        case .bottom, .bottomLeft, .bottomRight: 0
        case .center, .left, .right: 0.5
        case .top, .topLeft, .topRight: 1
        }
        return (left, bottom)
    }
}

/// An opaque color, written `#rrggbb` in the settings.
package struct HexColor: Codable, Equatable, Sendable {
    /// Red, green and blue, one byte each.
    private let value: UInt32

    package static let black = HexColor("#000000")!

    /// Parse `#rrggbb`, or return `nil` for anything else.
    package init?(_ text: String) {
        guard text.count == 7, text.first == "#", text.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt32(text.dropFirst(), radix: 16) else { return nil }
        self.value = value
    }

    package init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let color = HexColor(text)
        else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "\(text) is not a #rrggbb color") }
        self = color
    }

    package func encode(to encoder: any Encoder) throws {
        let digits = String(value, radix: 16)
        var container = encoder.singleValueContainer()
        try container.encode("#" + String(repeating: "0", count: 6 - digits.count) + digits)
    }

    /// The color, in sRGB.
    package var cgColor: CGColor {
        func channel(_ shift: UInt32) -> CGFloat { CGFloat(value >> shift & 0xff) / 255 }
        return CGColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
    }
}

/// How a wallpaper is placed on the screen.
package struct Layout: Codable, Equatable, Sendable {
    package var scaling = Scaling.fill
    /// Used by `Scaling.fill` only.
    package var anchor = Anchor.center
    /// Color of the bars left by `Scaling.fit`.
    package var background = HexColor.black

    /// Create the default layout: fill the screen, centered.
    package init() {}

    /// Return the part of an image to draw over a whole area, in unit coordinates from the bottom left.
    ///
    /// - Returns: The part that has the shape of the area for `.fill`, and the whole image otherwise.
    package func visiblePart(of image: CGSize, in area: CGSize) -> CGRect {
        guard scaling == .fill, image.width > 0, image.height > 0, area.width > 0, area.height > 0
        else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let scale = max(area.width / image.width, area.height / image.height)
        let width = min(1, area.width / (image.width * scale)), height = min(1, area.height / (image.height * scale))
        return CGRect(x: (1 - width) * anchor.cut.left, y: (1 - height) * anchor.cut.bottom, width: width, height: height)
    }
}
