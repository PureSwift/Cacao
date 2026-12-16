import CacaoRender
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import Cacao

/// Where the caret and selection of fields are. Text is 20 points, so
/// `FixedTextEngine` makes characters 10 wide and lines 24 tall.
@MainActor
@Suite struct TextFieldCaretTests {

    /// Counts what it's asked for.
    final class CountingEngine: TextEngine {
        var count = 0
        func layout(_ text: ResolvedText, in proposal: ProposedViewSize) -> TextLayout {
            count += 1
            return FixedTextEngine().layout(text, in: proposal)
        }
        func measure(_ text: ResolvedText, in proposal: ProposedViewSize) -> TextMeasurement {
            count += 1
            return FixedTextEngine().measure(text, in: proposal)
        }
    }

    func focused<V: View>(_ view: V, width: CGFloat, engine: any TextEngine = FixedTextEngine()) -> ViewGraph {
        let graph = ViewGraph(
            rootView: view.textFieldStyle(.plain).font(.system(size: 20)).frame(width: width).probe("field"),
            textEngine: engine
        )
        graph.layout(in: CGSize(width: 600, height: 400))
        graph.tap("field")
        graph.press(.down, .lineMovement)
        return graph
    }

    func field(_ text: Box<String>, axis: Axis = .horizontal) -> TextField<Text> {
        TextField("", text: text.binding, axis: axis)
    }

    /// The shapes drawn over the field, relative to it: its caret, or its
    /// selection.
    func overlays(_ graph: ViewGraph) -> [CGRect] {
        let field = graph.frame("field")
        func collect(_ list: DisplayList) -> [CGRect] {
            list.items.flatMap { item -> [CGRect] in
                switch item.value {
                case let .content(.shape(shape)):
                    [shape.path.boundingRect.offsetBy(dx: item.frame.minX - field.minX, dy: item.frame.minY - field.minY)]
                case .content: []
                case let .effect(_, nested): collect(nested)
                }
            }
        }
        return collect(graph.displayList())
    }

    func expectCaret(_ graph: ViewGraph, x: CGFloat, y: CGFloat, sourceLocation: SourceLocation = #_sourceLocation) {
        let overlays = overlays(graph)
        #expect(overlays.count == 1, sourceLocation: sourceLocation)
        guard let caret = overlays.first else { return }
        #expect(abs(caret.minX - x) < 0.01, "caret x \(caret.minX)", sourceLocation: sourceLocation)
        #expect(abs(caret.minY - y) < 0.01, "caret y \(caret.minY)", sourceLocation: sourceLocation)
        #expect(abs(caret.height - 24) < 0.01, sourceLocation: sourceLocation)
    }

    @Test func aSpaceAtTheEndMovesTheCaret() {
        let text = Box("ab")
        let graph = focused(field(text), width: 300)
        expectCaret(graph, x: 20, y: 0)
        graph.type(" ")
        expectCaret(graph, x: 30, y: 0)
    }

    @Test func aNewlineAtTheEndAddsOneLine() {
        let text = Box("one\n")
        let graph = focused(field(text, axis: .vertical), width: 300)
        #expect(abs(graph.frame("field").height - 48) < 0.01)
        expectCaret(graph, x: 0, y: 24)
    }

    @Test(arguments: [(TextAlignment.leading, 20.0), (.center, 160), (.trailing, 298.5)])
    func theCaretFollowsTheAlignment(alignment: TextAlignment, x: Double) {
        let graph = focused(
            TextEditor(text: Box("hello\nhi").binding).multilineTextAlignment(alignment),
            width: 300
        )
        expectCaret(graph, x: x, y: 24)
    }

    @Test func alignedTextIsDrawnWhereItsMeasured() throws {
        let graph = focused(TextEditor(text: Box("hello\nhi").binding).multilineTextAlignment(.trailing), width: 300)
        func text(_ list: DisplayList) -> CGRect? {
            list.items.lazy.compactMap { item in
                switch item.value {
                case .content(.text): item.frame
                case .content: nil
                case let .effect(_, nested): text(nested)
                }
            }.first
        }
        let frame = try #require(text(graph.displayList()))
        #expect(abs(frame.maxX - graph.frame("field").maxX) < 0.01)
        #expect(abs(frame.width - 50) < 0.01)
    }

    @Test func lineSpacingMovesTheCaretDown() {
        let graph = focused(TextEditor(text: Box("a\nb").binding).lineSpacing(10), width: 300)
        expectCaret(graph, x: 10, y: 34)
    }

    @Test func keysMoveWithinAWordBrokenAcrossLines() {
        let text = Box("abcdef")
        let graph = focused(field(text, axis: .vertical), width: 35)
        expectCaret(graph, x: 30, y: 24)
        graph.press(.home)
        expectCaret(graph, x: 0, y: 24)
        graph.press(.up)
        expectCaret(graph, x: 0, y: 0)
        graph.press(.down)
        expectCaret(graph, x: 0, y: 24)
        graph.press(.end)
        expectCaret(graph, x: 30, y: 24)
        // The end of the first line, where the second starts.
        graph.press(.up)
        expectCaret(graph, x: 30, y: 0)
        graph.press(.end)
        expectCaret(graph, x: 30, y: 0)
        graph.press(.down)
        expectCaret(graph, x: 30, y: 24)
        graph.press(.up)
        graph.type("!")
        #expect(text.value == "abc!def")
    }

    @Test func aLineLimitLimitsTheHeightOnly() {
        let text = Box("1\n2\n3\n4")
        let graph = focused(field(text, axis: .vertical).lineLimit(2), width: 300)
        #expect(abs(graph.frame("field").height - 48) < 0.01)
        // Scrolled to the caret, on the last line.
        expectCaret(graph, x: 10, y: 24)
        graph.press(.up)
        graph.press(.up)
        expectCaret(graph, x: 10, y: 0)
        graph.press(.down)
        expectCaret(graph, x: 10, y: 24)
        graph.type("!")
        #expect(text.value == "1\n2\n3!\n4")
    }

    @Test func textIsShownAsItWasTyped() {
        let graph = focused(field(Box("straße x")).textCase(.uppercase), width: 300)
        #expect(graph.texts == ["straße x"])
        expectCaret(graph, x: 80, y: 0)
    }

    @Test func aLongLineScrollsToTheCaret() {
        let graph = focused(field(Box("abcdefghij")), width: 50)
        expectCaret(graph, x: 48, y: 0)
        graph.press(.home)
        expectCaret(graph, x: 0, y: 0)
    }

    @Test func selectionCoversEachLine() {
        let graph = focused(TextEditor(text: Box("abc\n\nde").binding), width: 300)
        graph.press(.character("a"), .shortcut)
        #expect(overlays(graph).map(\.integral) == [CGRect(x: 0, y: 0, width: 30, height: 72)])
    }

    @Test func aClickMeasuresAtMostOnce() {
        let engine = CountingEngine()
        let graph = focused(field(Box(String(repeating: "a", count: 360))), width: 300, engine: engine)
        graph.press(.home)
        let frame = graph.frame("field")
        engine.count = 0
        graph.pointer(.began, at: CGPoint(x: frame.minX + 101, y: frame.midY))
        graph.pointer(.ended, at: CGPoint(x: frame.minX + 101, y: frame.midY))
        #expect(engine.count <= 1)
        graph.layout(in: graph.size)
        expectCaret(graph, x: 100, y: 0)
    }

    @Test func fixedTextMeasuresAsItsLaidOut() {
        let engine = FixedTextEngine()
        for (string, width) in [("  a b", 1000.0), ("aaa bbb", 35), ("aaa  bbb", 35), ("abcdefgh", 35), ("e\u{301}🇫🇷x", 25), ("a\n\nb\n", 100), ("", 50)] {
            let text = ResolvedText(runs: [.init(string: string, font: .init(size: 20), color: .init(red: 0, green: 0, blue: 0))])
            let proposal = ProposedViewSize(width: width, height: nil)
            let scalars = Array(string.unicodeScalars)
            let lines = engine.measure(text, in: proposal).lines.map { String(String.UnicodeScalarView(scalars[$0.range])) }
            #expect(lines == (string.isEmpty ? [""] : engine.layout(text, in: proposal).lines))
        }
    }
}
