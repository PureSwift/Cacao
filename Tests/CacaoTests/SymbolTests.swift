import CacaoRender
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import Cacao

@MainActor
@Suite struct SymbolTests {

    func drawing(_ graph: ViewGraph) -> DrawingContent? {
        graph.displayList().items.compactMap { item -> DrawingContent? in
            if case let .content(.drawing(drawing)) = item.value { return drawing }
            return nil
        }.first
    }

    @Test func symbolsDrawInTheForegroundAtTheFontSize() {
        let graph = layout(Image(systemName: "star.fill").foregroundStyle(.red).font(.system(size: 20)).probe("star"))
        #expect(graph.frame("star").size == CGSize(width: 20, height: 20))
        let shapes = drawing(graph)?.operations.compactMap { operation -> ShapeContent? in
            if case let .shape(shape, _) = operation { return shape }
            return nil
        } ?? []
        #expect(shapes.count == 1)
        #expect(shapes.first?.color == Color.red.resolve(in: EnvironmentValues()))
        if case .fill = shapes.first?.drawing { } else { Issue.record("A filled star") }
    }

    @Test func imageScaleSizesSymbols() {
        let graph = layout(HStack {
            Image(systemName: "plus").imageScale(.small).probe("small")
            Image(systemName: "plus").imageScale(.large).probe("large")
        }.font(.system(size: 20)))
        #expect(graph.frame("small").width == 16)
        #expect(graph.frame("large").width == 26)
    }

    @Test func strokesFollowTheFontWeight() {
        func lineWidth(_ weight: Font.Weight) -> CGFloat? {
            let graph = layout(Image(systemName: "house").font(.system(size: 100, weight: weight)))
            for case let .shape(shape, _) in drawing(graph)?.operations ?? [] {
                if case let .stroke(style) = shape.drawing { return style.lineWidth }
            }
            return nil
        }
        guard let light = lineWidth(.light), let regular = lineWidth(.regular), let bold = lineWidth(.bold) else {
            Issue.record("A stroked house")
            return
        }
        #expect(light < regular && regular < bold)
        // Phosphor's regular stroke: 16 of 256, enlarged like the glyph.
        #expect(abs(regular - 16.0 / 256 * 1.15) < 0.0001)
        #expect(abs(bold / regular - 1.5) < 0.0001)
    }

    @Test func originalSymbolsIgnoreTheForegroundStyle() {
        let graph = layout(Image(systemName: "heart.fill").renderingMode(.original).foregroundStyle(.red))
        let colors = (drawing(graph)?.operations ?? []).compactMap { operation -> Color.Resolved? in
            if case let .shape(shape, _) = operation { return shape.color }
            return nil
        }
        #expect(colors == [Color.primary.resolve(in: EnvironmentValues())])
    }

    @Test func unknownSymbolsKeepTheirSize() {
        let graph = layout(Image(systemName: "no.such.symbol").font(.system(size: 20)).probe("unknown"))
        #expect(graph.frame("unknown").size == CGSize(width: 20, height: 20))
        #expect(drawing(graph) == nil)
    }
}
