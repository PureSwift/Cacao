import CacaoRender
import Foundation
import Testing
@testable import Cacao
@testable import CacaoCompositor

@MainActor
@Suite struct TextMeasurementTests {
    func text(_ string: String) -> ResolvedText {
        ResolvedText(runs: [.init(
            string: string,
            font: .init(size: 20),
            color: .init(red: 0, green: 0, blue: 0)
        )], alignment: .leading, lineLimit: nil)
    }

    @Test func proportionalBoundariesAndHitTesting() throws {
        let engine = SilicaTextEngine()
        let value = text("WiW")
        let measured = engine.measure(value, in: .unspecified)
        let line = try #require(measured.lines.first)
        let stops = line.boundaries
        #expect(stops.count == 4)
        #expect(stops[1].x - stops[0].x > stops[2].x - stops[1].x)
        #expect(abs(line.frame.width - engine.layout(value, in: .unspecified).size.width) < 1)
        for stop in stops {
            #expect(measured.offset(nearest: CGPoint(x: stop.x, y: line.baseline)) == stop.offset)
        }
        let middle = (stops[1].x + stops[2].x) / 2
        #expect(measured.offset(nearest: CGPoint(x: middle - 0.01, y: 0)) == 1)
        #expect(measured.offset(nearest: CGPoint(x: middle + 0.01, y: 0)) == 2)
        #expect(measured.offset(nearest: CGPoint(x: -100, y: -100)) == 0)
        #expect(measured.offset(nearest: CGPoint(x: 1000, y: 1000)) == 3)
    }

    @Test func emptyTextHasCaret() throws {
        let result = SilicaTextEngine().measure(text(""), in: .unspecified)
        #expect(result.lines.count == 1)
        let caret = try #require(result.caretRect(for: 0))
        #expect(caret.height > 0)
        #expect(caret.minX == 0)
        #expect(result.offset(nearest: .zero) == 0)
        #expect(result.caretRect(for: 1) == nil)
    }

    @Test func wrapsAndPreservesSourceOffsets() throws {
        let engine = SilicaTextEngine()
        var value = text("Hello world\n\nW\n")
        value.lineSpacing = 4
        let wordWidth = max(
            engine.layout(text("Hello"), in: .unspecified).size.width,
            engine.layout(text("world"), in: .unspecified).size.width
        )
        let proposal = ProposedViewSize(width: wordWidth + 1, height: nil)
        let result = engine.measure(value, in: proposal)
        #expect(result.lines.count == engine.layout(value, in: proposal).lines.count)
        #expect(result.lines.count == 5)
        #expect(result.lines.map { $0.boundaries.first?.offset } == [0, 6, 12, 13, 15])
        for line in result.lines {
            let stop = try #require(line.boundaries.first)
            #expect(result.offset(nearest: CGPoint(x: stop.x, y: line.frame.midY)) == stop.offset)
        }
        #expect(result.lines[1].frame.minY == result.lines[0].frame.height + 4)
    }

    @Test func scalarOffsetsAndAlignment() throws {
        let engine = SilicaTextEngine()
        var value = text("é😀e\u{301}")
        value.alignment = .trailing
        let result = engine.measure(value, in: .init(width: 200, height: nil))
        let line = try #require(result.lines.first)
        #expect(line.boundaries.map(\.offset) == [0, 1, 2, 3, 4])
        #expect(abs(line.frame.maxX - 200) < 0.001)
        #expect(result.caretRect(for: -1) == nil)
        #expect(result.caretRect(for: 5) == nil)
    }

    @Test func truncationOnlyExposesVisibleEdges() throws {
        let engine = SilicaTextEngine()
        var value = text("WWWWWWWW")
        value.lineLimit = 1
        let result = engine.measure(value, in: .init(width: 45, height: nil))
        let line = try #require(result.lines.first)
        #expect(result.lines.count == 1)
        #expect(line.boundaries.last?.offset == 8)
        #expect(result.caretRect(for: 5) == nil)
        #expect(result.offset(nearest: CGPoint(x: 1000, y: 0)) == 8)
    }

    @Test func softWrapUsesNextLineForCaret() throws {
        let engine = SilicaTextEngine()
        let width = engine.layout(text("W"), in: .unspecified).size.width + 0.1
        let result = engine.measure(text("WWW"), in: .init(width: width, height: nil))
        #expect(result.lines.count == 3)
        #expect(result.caretRect(for: 1)?.minY == result.lines[1].frame.minY)
    }

    // MARK: Ranges, clusters and selection

    @Test func linesHaveTheRangesTheyShow() {
        let engine = SilicaTextEngine()
        let width = engine.layout(text("WWW"), in: .unspecified).size.width + 1
        let result = engine.measure(text("WWWWW WW\n\nb\n"), in: .init(width: width, height: nil))
        #expect(result.lines.map(\.range) == [0..<3, 3..<5, 6..<8, 9..<9, 10..<11, 12..<12])
    }

    /// "abc ABG def", where the capitals are right to left: they're drawn
    /// as "abc GBA def", 10 points each.
    var mixed: TextMeasurement {
        let order = [0, 1, 2, 3, 6, 5, 4, 7, 8, 9, 10]
        return TextMeasurement(lines: [.init(
            frame: CGRect(x: 0, y: 0, width: 110, height: 20),
            baseline: 15,
            boundaries: (0...11).map { .init(offset: $0, x: CGFloat($0) * 10) },
            range: 0..<11,
            clusters: order.enumerated().map { position, offset in
                .init(
                    range: offset..<offset + 1,
                    minX: CGFloat(position) * 10,
                    maxX: CGFloat(position) * 10 + 10,
                    isRightToLeft: (4...6).contains(offset)
                )
            }
        )])
    }

    @Test func selectionOfBothDirectionsIsInParts() {
        func spans(_ range: Range<Int>) -> [[CGFloat]] {
            mixed.selectionRects(for: range).map { [$0.minX, $0.maxX] }
        }
        #expect(spans(0..<11) == [[0, 110]])
        #expect(spans(2..<5) == [[20, 40], [60, 70]])
        #expect(spans(4..<7) == [[40, 70]])
        #expect(spans(5..<5).isEmpty)
    }

    @Test func clicksInRightToLeftTextAreMirrored() {
        func offset(_ x: CGFloat) -> Int? {
            mixed.offset(nearest: CGPoint(x: x, y: 10))
        }
        #expect(offset(32) == 3)
        #expect(offset(38) == 4)
        #expect(offset(42) == 7)
        #expect(offset(48) == 6)
        #expect(offset(68) == 4)
        #expect(offset(72) == 7)
        #expect(offset(500) == 11)
    }

    @Test func clustersFollowTheBoundaries() {
        let line = TextMeasurement.Line(
            frame: CGRect(x: 0, y: 0, width: 20, height: 20),
            baseline: 15,
            boundaries: [.init(offset: 2, x: 0), .init(offset: 1, x: 10), .init(offset: 0, x: 20)]
        )
        #expect(line.range == 0..<2)
        #expect(line.clusters.map(\.range) == [1..<2, 0..<1])
        #expect(line.clusters.map(\.isRightToLeft) == [true, true])
    }

    @Test func selectedLineBreaksHaveRectangles() {
        let engine = SilicaTextEngine()
        let result = engine.measure(text("ab\n\ncd"), in: .unspecified)
        #expect(result.selectionRects(for: 0..<6).map(\.minY) == result.lines.map(\.frame.minY))
        #expect(result.selectionRects(for: 2..<3).map(\.width) == [0])
    }

    // MARK: Fields in real fonts

    /// The caret's rectangle in an editor with the caret at an offset.
    func caret(in string: String, at offset: Int, width: CGFloat) -> (content: TextInputContent, caret: CGRect, measurement: TextMeasurement) {
        let state = TextEditorState()
        state.select(offset, extending: false)
        let content = TextInputContent(resolved: text(string), engine: SilicaTextEngine(), isMultiline: true, state: state)
        let measurement = content.measurement(width: width)
        return (content, content.caretRect(width: width, in: measurement), measurement)
    }

    @Test(arguments: ["a\r\nb\r\nc", "a\u{2028}b c\nd", "one two\nthree\n\nW\n", "漢字漢字漢字漢字漢字"])
    func everyOffsetHasACaretOnItsLine(string: String) {
        for offset in 0...string.unicodeScalars.count {
            let (content, caret, measurement) = caret(in: string, at: offset, width: 70)
            let line = measurement.lines.first { offset <= $0.range.upperBound }
            #expect(caret.minY == line?.frame.minY)
            // A click on the caret comes back to it.
            let hit = content.index(at: CGPoint(x: caret.minX, y: caret.midY), in: measurement)
            #expect(hit.index == offset || measurement.lines.contains { $0.xPosition(for: hit.index) == $0.xPosition(for: offset) })
        }
    }

    @Test func aTrailingSpaceMovesTheCaretInARealFont() {
        #expect(caret(in: "ab ", at: 3, width: 200).caret.minX > caret(in: "ab", at: 2, width: 200).caret.minX)
    }
}
