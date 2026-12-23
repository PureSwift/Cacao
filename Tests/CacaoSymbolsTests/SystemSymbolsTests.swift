import Testing
@testable import CacaoSymbols

@Suite struct SystemSymbolsTests {

    /// The bounds of all of a symbol's parts together.
    func union(_ parts: [SymbolPart]) -> SymbolRect? {
        let rects = parts.compactMap(\.path.bounds)
        guard let first = rects.first else { return nil }
        var (minX, minY) = (first.x, first.y)
        var (maxX, maxY) = (first.x + first.width, first.y + first.height)
        for rect in rects.dropFirst() {
            minX = min(minX, rect.x)
            minY = min(minY, rect.y)
            maxX = max(maxX, rect.x + rect.width)
            maxY = max(maxY, rect.y + rect.height)
        }
        return SymbolRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    @Test func enclosedSymbolsKnockOutTheirGlyph() {
        // Phosphor has no trash in a circle, so Cacao encloses its trash.
        let trash = SystemSymbols.parts(named: "trash")?.count ?? 0
        let parts = SystemSymbols.parts(named: "trash.circle.fill")
        #expect(trash > 0)
        #expect(parts?.count == trash + 1)
        #expect(parts?.first?.isFilled == true)
        #expect(parts?.last?.isKnockout == true)
        #expect(SystemSymbols.parts(named: "trash.circle")?.last?.isKnockout == false)
        #expect(SystemSymbols.parts(named: "trash.square")?.count == trash + 1)
        #expect(SystemSymbols.parts(named: "no.such.symbol") == nil)
        #expect(SystemSymbols.parts(named: "no.such.symbol.circle.fill") == nil)
    }

    @Test func symbolNamesAcrossCategoriesHaveDrawings() {
        let names = [
            "chevron.right", "arrow.up.right", "arrow.triangle.2.circlepath", "square.and.arrow.up",
            "plus", "xmark", "checkmark", "magnifyingglass", "gearshape", "house", "person.2",
            "trash", "folder.badge.plus", "doc.on.doc", "envelope.open", "bell", "bookmark",
            "calendar", "clock", "photo", "camera", "play", "speaker.wave.2", "mic", "wifi",
            "battery.100percent", "cart", "creditcard", "sidebar.left", "text.alignleft",
            "airplane", "cloud.rain", "sun.max", "moon", "bolt", "leaf", "chart.bar", "trophy",
            // Names Cacao draws itself, which Phosphor has nothing for.
            "info",
        ]
        for name in names {
            #expect(SystemSymbols.parts(named: name)?.isEmpty == false, "\(name)")
        }
        #expect(SystemSymbols.glyphNameCount > 500)
    }

    @Test func otherNamesForASymbolDrawTheSame() {
        func paths(_ name: String) -> [SymbolPath]? { SystemSymbols.parts(named: name)?.map(\.path) }
        #expect(paths("chevron.backward") == paths("chevron.left"))
        #expect(paths("gear") == paths("gearshape"))
        #expect(paths("multiply.circle.fill") == paths("xmark.circle.fill"))
        #expect(paths("chevron.left") != paths("chevron.right"))
    }

    @Test func filledSymbolsHaveTheirOwnDrawing() {
        for name in ["heart", "house", "bell", "person", "folder", "checkmark.circle", "exclamationmark.triangle"] {
            let outline = SystemSymbols.parts(named: name)
            let filled = SystemSymbols.parts(named: name + ".fill")
            #expect(outline?.contains { !$0.isFilled } == true, "\(name)")
            #expect(filled?.isEmpty == false && filled?.allSatisfy(\.isFilled) == true, "\(name).fill")
            #expect(filled?.contains(where: \.isKnockout) == false, "\(name).fill")
        }
    }

    @Test func slashedSymbolsUsePhosphorsOrAreStruckThrough() {
        // Phosphor draws a slashed bell.
        #expect(SystemSymbols.parts(named: "bell.slash")?.map(\.path) == SystemSymbols.glyph("bell.slash", filled: false)?.map(\.path))
        // It has no slashed trash, so the trash gets a stroke through it.
        #expect(SystemSymbols.glyph("trash.slash", filled: false) == nil)
        let trash = SystemSymbols.parts(named: "trash")?.count ?? 0
        let slashed = SystemSymbols.parts(named: "trash.slash")
        #expect(slashed?.count == trash + 1)
        #expect(slashed?.last?.isFilled == false)
        #expect(slashed?.last?.isKnockout == false)
        #expect(SystemSymbols.parts(named: "trash.slash.fill")?.first?.isFilled == true)
        #expect(SystemSymbols.parts(named: "trash.slash.circle.fill")?.count == trash + 2)
    }

    @Test func mirroredSymbolsFaceTheOtherWay() {
        func bounds(_ name: String) -> SymbolRect? { SystemSymbols.parts(named: name).flatMap(union) }
        guard let left = bounds("sidebar.left"), let right = bounds("sidebar.right") else {
            Issue.record("Sidebars")
            return
        }
        #expect(abs(left.x - (1 - (right.x + right.width))) < 0.001)
        #expect(SystemSymbols.parts(named: "sidebar.left")?.map(\.path) != SystemSymbols.parts(named: "sidebar.right")?.map(\.path))
    }

    @Test func symbolsStayAboutTheirSquare() {
        for name in ["house", "star.fill", "gearshape", "globe", "arrow.left", "person.2.fill", "battery.100percent"] {
            guard let bounds = SystemSymbols.parts(named: name).flatMap(union) else {
                Issue.record("\(name)")
                continue
            }
            #expect(bounds.x > -0.1 && bounds.y > -0.1 && bounds.x + bounds.width < 1.1 && bounds.y + bounds.height < 1.1, "\(name)")
            #expect(max(bounds.width, bounds.height) > 0.6, "\(name)")
        }
    }

    @Test func lineWidthsFollowTheWeight() {
        // Phosphor's regular stroke: 16 of 256, enlarged like the glyph.
        #expect(abs(SystemSymbols.lineWidth(weight: 400) - 16.0 / 256 * 1.15) < 0.0001)
        #expect(abs(SystemSymbols.lineWidth(weight: 700) / SystemSymbols.lineWidth(weight: 400) - 1.5) < 0.0001)
        #expect(SystemSymbols.lineWidth(weight: 300) < SystemSymbols.lineWidth(weight: 400))
        // Between Phosphor's weights, in between; past them, the nearest.
        #expect(abs(SystemSymbols.lineWidth(weight: 550) - 20.0 / 256 * 1.15) < 0.0001)
        #expect(SystemSymbols.lineWidth(weight: 50) == SystemSymbols.lineWidth(weight: 100))
        #expect(SystemSymbols.lineWidth(weight: 1000) == SystemSymbols.lineWidth(weight: 900))
    }

    @Test func ellipsesAreFourCurvesInTheirRectangle() {
        let path = SymbolPath(ellipseIn: SymbolRect(x: 0.2, y: 0.1, width: 0.6, height: 0.4))
        guard case let .move(start)? = path.elements.first else {
            Issue.record("An ellipse starts with a move")
            return
        }
        // It starts at its rightmost point.
        #expect(abs(start.x - 0.8) < 1e-9 && abs(start.y - 0.3) < 1e-9)
        #expect(path.elements.count == 6)
        #expect(path.elements.last == .closeSubpath)
        let bounds = path.bounds
        #expect(bounds.map { abs($0.x - 0.2) < 1e-9 && abs($0.y - 0.1) < 1e-9 && abs($0.width - 0.6) < 1e-9 && abs($0.height - 0.4) < 1e-9 } == true)
    }

    @Test func roundedRectanglesLimitTheirCorners() {
        let rect = SymbolRect(x: 0, y: 0, width: 1, height: 0.5)
        // A radius past half a side is cut to it, along that side only.
        #expect(SymbolPath(roundedRect: rect, cornerRadius: 2) == SymbolPath(roundedRect: rect, cornerRadius: 0.5))
        #expect(SymbolPath(roundedRect: rect, cornerRadius: 2) != SymbolPath(roundedRect: rect, cornerRadius: 0.25))
        // No radius is a plain rectangle.
        var plain = SymbolPath()
        plain.addRect(rect)
        #expect(SymbolPath(roundedRect: rect, cornerRadius: 0) == plain)
        #expect(plain.elements.count == 5)
    }

    @Test func scalingAboutTheCenterKeepsTheCenter() {
        let path = SymbolPath { $0.addLines([SymbolPoint(x: 0, y: 0), SymbolPoint(x: 0.5, y: 0.5), SymbolPoint(x: 1, y: 1)]) }
        #expect(path.scaledAboutCenter(by: 0.5).elements == [
            .move(to: SymbolPoint(x: 0.25, y: 0.25)), .line(to: SymbolPoint(x: 0.5, y: 0.5)), .line(to: SymbolPoint(x: 0.75, y: 0.75)),
        ])
        #expect(SymbolPath().bounds == nil)
    }
}
