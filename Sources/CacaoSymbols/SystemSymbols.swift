//
//  SystemSymbols.swift
//  CacaoSymbols
//
//  Created by Alsey Coleman Miller on 12/23/26.
//

/// One part of a symbol: a path that is stroked or filled in the symbol's
/// color, or knocked out of the parts before it.
public struct SymbolPart: Hashable, Sendable {

    /// The part's outline, in the symbol's unit square.
    public var path: SymbolPath

    /// Whether the path is filled; otherwise it is stroked, with round caps
    /// and joins, at the symbol's line width.
    public var isFilled: Bool

    /// Whether the part is drawn as a hole in the parts before it, not in
    /// the symbol's color.
    public var isKnockout: Bool

    /// A part from a path, filled or stroked, knocked out or not.
    public init(path: SymbolPath, isFilled: Bool, isKnockout: Bool = false) {
        self.path = path
        self.isFilled = isFilled
        self.isKnockout = isKnockout
    }
}

/// Drawings for system symbol names, in a unit square.
///
/// Most are Phosphor Icons' (`SymbolGlyphs.swift`, generated from them);
/// a few are drawn here, and a `.circle`, `.square` or `.slash` name
/// without a drawing encloses or strikes through its symbol.
public enum SystemSymbols {

    /// The parts of the symbol with a name, in drawing order, or nil for a
    /// name without a drawing. A name ending in `.fill` is the filled
    /// variant of the name before it.
    public static func parts(named name: String) -> [SymbolPart]? {
        var name = name
        var filled = false
        if name.hasSuffix(".fill") {
            filled = true
            name.removeLast(5)
        }
        return parts(name, filled: filled)
    }

    /// The width of a symbol's strokes, in its unit square, at a font weight
    /// from 100 (ultralight) to 900 (black): Phosphor's thin, light, regular
    /// and bold widths at those weights, and between them in between.
    public static func lineWidth(weight: Int) -> Double {
        let widths: [(weight: Double, width: Double)] = [(100, 8), (300, 12), (400, 16), (700, 24), (900, 28)]
        let weight = min(max(Double(weight), 100), 900)
        var width = widths[0].width
        for (lower, upper) in zip(widths, widths.dropFirst()) where weight >= lower.weight {
            width = lower.width + (upper.width - lower.width) * (weight - lower.weight) / (upper.weight - lower.weight)
        }
        return width * 1.15 / 256
    }

    /// The parts of a symbol named without `.fill`, outlined or filled.
    private static func parts(_ name: String, filled: Bool) -> [SymbolPart]? {
        if let parts = glyph(name, filled: filled) ?? ownGlyph(name, filled: filled) {
            return parts
        }
        // A shape enclosing a glyph: the glyph knocked out of a filled shape.
        for (suffix, enclosure) in [(".circle", SymbolPath(ellipseIn: SymbolRect.unit.insetBy(dx: 0.04, dy: 0.04))),
                                    (".square", SymbolPath(roundedRect: SymbolRect.unit.insetBy(dx: 0.06, dy: 0.06), cornerRadius: 0.18))]
        where name.hasSuffix(suffix) {
            guard let inner = parts(String(name.dropLast(suffix.count)), filled: false) else { return nil }
            let scaled = inner.map { part -> SymbolPart in
                var part = part
                part.path = part.path.scaledAboutCenter(by: 0.55)
                part.isKnockout = filled
                return part
            }
            return [SymbolPart(path: enclosure, isFilled: filled)] + scaled
        }
        // A glyph struck through.
        if name.hasSuffix(".slash") {
            guard let inner = parts(String(name.dropLast(6)), filled: filled) else { return nil }
            return inner + [SymbolPart(path: lines([(0.12, 0.1), (0.88, 0.9)]), isFilled: false)]
        }
        return nil
    }

    /// Builds a symbol's parts from the calls of a generated drawing.
    struct Glyph {

        var parts = [SymbolPart]()

        private var path = SymbolPath()

        mutating func m(_ x: Double, _ y: Double) {
            path.move(to: SymbolPoint(x: x, y: y))
        }

        mutating func l(_ x: Double, _ y: Double) {
            path.addLine(to: SymbolPoint(x: x, y: y))
        }

        mutating func c(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x: Double, _ y: Double) {
            path.addCurve(to: SymbolPoint(x: x, y: y), control1: SymbolPoint(x: x1, y: y1), control2: SymbolPoint(x: x2, y: y2))
        }

        mutating func z() {
            path.closeSubpath()
        }

        mutating func stroke() {
            parts.append(SymbolPart(path: path, isFilled: false))
            path = SymbolPath()
        }

        mutating func fill() {
            parts.append(SymbolPart(path: path, isFilled: true))
            path = SymbolPath()
        }
    }
}
