import AppKit
import XCTest
@testable import Sasu

final class MarkdownTextTests: XCTestCase {
    func testMixedJapaneseSearchQueryUsesFallbackFontsWithoutLosingText() throws {
        let markdown = #"("イオンモール成田" OR "成田イオン") (デロリアン OR デロリアン乗車撮影会) since:2026-09-13"#
        let renderedText = attributedMarkdownText(markdown, fontSize: 13)

        XCTAssertEqual(renderedText.string, markdown)

        let japaneseRange = (renderedText.string as NSString).range(of: "イオンモール成田")
        let japaneseFont = try XCTUnwrap(
            renderedText.attribute(.font, at: japaneseRange.location, effectiveRange: nil) as? NSFont
        )
        let latinRange = (renderedText.string as NSString).range(of: "since")
        let latinFont = try XCTUnwrap(
            renderedText.attribute(.font, at: latinRange.location, effectiveRange: nil) as? NSFont
        )

        XCTAssertNotEqual(japaneseFont.fontName, NSFont.systemFont(ofSize: 13).fontName)
        XCTAssertEqual(latinFont.fontName, NSFont.systemFont(ofSize: 13).fontName)
    }

    func testJapaneseInCodeGetsAFontThatHasItsGlyphs() throws {
        let markdown = "Keep **Post code** as `1100004`.\n\n```\n東京都台東区下谷１－２－３\n```"
        let renderedText = attributedMarkdownText(markdown, fontSize: 13)
        let string = renderedText.string as NSString
        let fullRange = NSRange(location: 0, length: string.length)

        renderedText.enumerateAttribute(.inlinePresentationIntent, in: fullRange) { value, _, _ in
            XCTAssertNil(value, "AppKit would draw the intent in its own fonts")
        }

        let japaneseRange = string.range(of: "東京都台東区下谷")
        XCTAssertNotEqual(japaneseRange.location, NSNotFound)
        for offset in 0..<japaneseRange.length {
            let location = japaneseRange.location + offset
            let font = try XCTUnwrap(renderedText.attribute(.font, at: location, effectiveRange: nil) as? NSFont)
            var character = string.character(at: location)
            var glyph: CGGlyph = 0
            XCTAssertTrue(
                CTFontGetGlyphsForCharacters(font as CTFont, &character, &glyph, 1),
                "\(font.fontName) has no glyph for \(string.substring(with: NSRange(location: location, length: 1)))"
            )
        }

        let codeFont = try XCTUnwrap(
            renderedText.attribute(.font, at: string.range(of: "1100004").location, effectiveRange: nil) as? NSFont
        )
        XCTAssertTrue(codeFont.isFixedPitch)

        let boldFont = try XCTUnwrap(
            renderedText.attribute(.font, at: string.range(of: "Post code").location, effectiveRange: nil) as? NSFont
        )
        XCTAssertTrue(boldFont.fontDescriptor.symbolicTraits.contains(.bold))
    }
}
