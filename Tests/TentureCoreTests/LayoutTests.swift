import CoreGraphics
import Foundation
import Testing
@testable import TentureCore

struct LayoutTests {
    private let square = CGSize(width: 100, height: 100)

    @Test(arguments: [
        (.center, 0.25, 0.25), (.top, 0.25, 0.5), (.bottom, 0.25, 0), (.left, 0, 0.25), (.right, 0.5, 0.25),
        (.topLeft, 0, 0.5), (.bottomRight, 0.5, 0),
    ] as [(Anchor, CGFloat, CGFloat)])
    func `fill cuts the side away from the anchor`(anchor: Anchor, x: CGFloat, y: CGFloat) {
        var layout = Layout()
        layout.anchor = anchor
        // Only one direction is cut at a time: wide image, then tall image.
        let wide = layout.visiblePart(of: CGSize(width: 200, height: 100), in: square)
        let tall = layout.visiblePart(of: CGSize(width: 100, height: 200), in: square)
        #expect(wide == CGRect(x: x, y: 0, width: 0.5, height: 1))
        #expect(tall == CGRect(x: 0, y: y, width: 1, height: 0.5))
    }

    @Test(arguments: [Scaling.fit, .stretch])
    func `fit and stretch keep the whole image`(scaling: Scaling) {
        var layout = Layout()
        layout.scaling = scaling
        layout.anchor = .top
        #expect(layout.visiblePart(of: CGSize(width: 300, height: 100), in: square) == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    @Test func `colors are read and written as hexadecimal`() throws {
        let color = try #require(HexColor("#0a80FF"))
        #expect(color.cgColor.components?.map { ($0 * 255).rounded() } == [10, 128, 255, 255])
        #expect(try JSONEncoder().encode([color]) == Data(##"["#0a80ff"]"##.utf8))
        for text in ["", "0a80ff", "#0a80f", "#0a80fg", "#+a80ff", "red"] { #expect(HexColor(text) == nil) }
    }

    @Test func `settings give the layout and options win`() throws {
        let json = ##"{"directory":"/","exclude":[],"transition":"fade","duration":1,"scaling":"fit","anchor":"top-left","background":"#ffffff"}"##
        let settings = try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
        #expect(settings.layout.scaling == .fit && settings.layout.anchor == .topLeft)
        #expect(settings.layout.background == HexColor("#ffffff"))
        #expect(Settings().layout == Layout())
        let bad = json.replacingOccurrences(of: "#ffffff", with: "white")
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Settings.self, from: Data(bad.utf8)) }

        let command = try Command(arguments: ["random", "--scaling", "stretch", "--anchor", "bottom"])
        guard case .change(_, let options) = command else { Issue.record("not a change"); return }
        let layout = options.layout(over: settings.layout)
        #expect(layout.scaling == .stretch && layout.anchor == .bottom && layout.background == HexColor("#ffffff"))
        for arguments in [["random", "--scaling", "tile"], ["random", "--anchor", "middle"], ["random", "--anchor"]] {
            #expect(throws: TentureError.usage) { try Command(arguments: arguments) }
        }
    }
}
