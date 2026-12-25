@testable import PocketArchive
import SwiftUI
import XCTest

/// Names in the fonts they are really drawn in: a wall counts letters to know how many lines a name takes before it is drawn, and
/// tiles reserve room for names of two lines.
@MainActor
final class NameWidthTests: XCTestCase {
    private let long = ["Team Rocket's Mewtwo ex", "Ethan's Ho-Oh ex", "Iono's Kilowattrel", "N's Reshiram", "Rapid Strike Style Mustard", "Professor's Research (Magnolia)", "Mewtwo & Mew-GX",
                        "Reshiram & Charizard-GX", "Single Strike Scroll of the Fanged Dragon", "Team Galactic's Invention G-107 Technical Machine G", "Galarian Obstagoon", "Shadow Rider Calyrex VMAX",
                        "Porygon2", "Zygarde 10% Forme", "Mr. Mime", "Ho-Oh", "Dark Dragonite", "_____'s Pikachu", "M Charizard-EX", "Lt. Surge's Raichu ex", "Hisuian Goodra VSTAR", "Radiant Greninja"]

    private func height(_ v: some View, _ width: CGFloat) -> CGFloat { UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: width, height: 1000)).height }

    /// How much is drawn. Less of it means that letters were left out or made smaller.
    private func ink(_ v: some View) throws -> Double {
        let r = ImageRenderer(content: v.multilineTextAlignment(.center).foregroundStyle(Color.black).frame(width: 132, height: 90, alignment: .top)); r.scale = 2
        let image = try XCTUnwrap(r.uiImage?.cgImage), w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        bytes.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return stride(from: 3, to: bytes.count, by: 4).reduce(0.0) { $0 + Double(bytes[$1]) }
    }

    /// A line too few, and a name would lie on the row below it. A line too many leaves a gap, which only a few names may do.
    func testAWallKnowsHowManyLinesANameTakes() throws {
        let catalog = try CatalogStore(root: XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
        let names = Set(catalog.search("e", scope: .both).map(\.title)).sorted() + long
        XCTAssertGreaterThan(names.count, 100)
        let style = LetteringStyle.card, widths = LetterWidths.names(style.size), labels = LetterWidths.labels(12)
        let one = height(Lettering("Ag", style), 1000), two = height(Lettering("Ag\nAg", style), 1000), small = height(Text("Ag").font(.caption.weight(.semibold)), 1000)
        print("TOP lines of a name: one \(one), two \(two), with figures \(height(Lettering("20", style), 1000)) and \(height(Lettering("20\n26", style), 1000)), label \(small)")
        for n in ["Energy Removal", "Energy Retrieval", "M Charizard-EX", "Dark Dragonite", "Iono's Kilowattrel", "Porygon2"] {
            let drawn = { (v: AnyView) in UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: 1000, height: 1000)).width }
            let sizes = [15, 15.5, 16].map { drawn(AnyView(Text(n).font(.custom(style.faces.letters, size: $0, relativeTo: style.relativeTo)))) }
            print("TOP \(n) is \(drawn(AnyView(Lettering(n, style)))) wide, counted \(widths.needs(n).one); in letters of 15, 15.5 and 16 points \(sizes)")
        }
        for width in [112.6, 175, 241] {
            var more = 0
            for n in names {
                let real = Int(((height(Lettering(n, style).fits(CaptionLines.most, downTo: 0.8), width) - one) / (two - one)).rounded()) + 1, counted = widths.lines([n], at: width)
                XCTAssertLessThanOrEqual(real, counted, "\(n) at \(width), counted \(widths.needs(n))")
                if counted > real { more += 1; print("TOP a line too many for \(n) at \(width)") }
                let label = Int((height(Text(n).font(.caption.weight(.semibold)).fits(CaptionLines.most, downTo: 0.85), width) / small).rounded()), said = labels.lines([n], at: width)
                XCTAssertLessThanOrEqual(label, said, "label \(n) at \(width)")
                if said > label { more += 1; print("TOP a line too many for the label \(n) at \(width)") }
            }
            XCTAssertLessThanOrEqual(more, names.count / 25, "at \(width)")
        }
    }

    /// Set names under a logo, in a tile with room for two lines: whole, and as large as they would be with all the room in the world.
    func testSetNamesAreWholeAndLarge() throws {
        for n in ["McDonald's Collection 2026", "Scarlet & Violet—151", "Base Set", "Perfect Order", "XY—BREAKpoint", "151", "Team Rocket Returns", "Pokémon Card 151"] {
            let whole = try ink(Lettering(n, .card).fixedSize(horizontal: false, vertical: true))
            XCTAssertEqual(try ink(Lettering(n, .card).reserving(2, downTo: 0.7)) / whole, 1, accuracy: 0.02, n)
            XCTAssertEqual(try ink(VStack(spacing: 2) { Lettering(n, .card).fits(2, downTo: 0.75); Text("2026") }.frame(height: 60)) / ink(VStack(spacing: 2) { Lettering(n, .card).fixedSize(horizontal: false, vertical: true); Text("2026") }), 1, accuracy: 0.02, n)
            print("TOP \(n): \(try ink(Lettering(n, .card).lineLimit(2, reservesSpace: true)) / whole) of its letters with room reserved the usual way")
        }
        XCTAssertEqual(height(Lettering("Base Set", .card).reserving(2), 132), height(Lettering("McDonald's Collection 2026", .card).reserving(2), 132), accuracy: 0.01, "tiles beside each other are equally tall")
    }
}
