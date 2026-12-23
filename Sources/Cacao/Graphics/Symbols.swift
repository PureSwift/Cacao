//
//  Symbols.swift
//  Cacao
//
//  Created by Alsey Coleman Miller on 11/13/26.
//

import CacaoRender
import CacaoSymbols
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// System symbols drawn in the foreground style at the size of the current
/// font, from `CacaoSymbols`' drawings.
internal enum Symbols {

    /// One part of a symbol: a stroked or filled path, in the foreground
    /// style or knocked out in white.
    struct Part {
        var path: Path
        var isFilled: Bool
        var isKnockout = false
    }

    /// The parts of a symbol, or nil for a name without a drawing.
    static func parts(_ name: String) -> [Part]? {
        SystemSymbols.parts(named: name)?.map { part in
            Part(path: Path(part.path), isFilled: part.isFilled, isKnockout: part.isKnockout)
        }
    }

    /// The width of a symbol's strokes, in its unit square, at a font weight.
    static func lineWidth(weight: Int) -> CGFloat {
        CGFloat(SystemSymbols.lineWidth(weight: weight))
    }

    /// The symbol drawn in a rectangle: its parts, scaled, in a color or
    /// gradient, with strokes of a weight.
    static func drawing(_ parts: [Part], in rect: CGRect, color: Color.Resolved, gradient: GradientPaint?, weight: Int) -> DrawingContent {
        let lineWidth = lineWidth(weight: weight)
        var state = DrawingState()
        state.transform = Transform2D.scale(rect.width, rect.height).concatenating(.translation(rect.minX, rect.minY))
        let white = Color.Resolved(red: 1, green: 1, blue: 1)
        // Gradients are in the rectangle's space; parts are in the unit square.
        let unitGradient = gradient.map { GradientPaint(stops: $0.stops, geometry: $0.geometry.unscaled(from: rect)) }
        return DrawingContent(operations: parts.map { part in
            let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            let content = ShapeContent(
                path: part.path,
                color: part.isKnockout ? white : color,
                drawing: part.isFilled ? .fill(FillStyle()) : .stroke(style),
                gradient: part.isKnockout ? nil : unitGradient
            )
            return .shape(content, state)
        })
    }
}

extension Path {

    /// A path with a symbol path's steps.
    init(_ symbol: SymbolPath) {
        self.init()
        func point(_ point: SymbolPoint) -> CGPoint { CGPoint(x: point.x, y: point.y) }
        for element in symbol.elements {
            switch element {
            case let .move(to): move(to: point(to))
            case let .line(to): addLine(to: point(to))
            case let .quadCurve(to, control): addQuadCurve(to: point(to), control: point(control))
            case let .curve(to, control1, control2): addCurve(to: point(to), control1: point(control1), control2: point(control2))
            case .closeSubpath: closeSubpath()
            }
        }
    }
}

extension GradientPaint.Geometry {

    /// The geometry in a unit square drawn stretched over `rect`.
    func unscaled(from rect: CGRect) -> GradientPaint.Geometry {
        func map(_ point: CGPoint) -> CGPoint {
            CGPoint(x: (point.x - rect.minX) / max(rect.width, 0.001), y: (point.y - rect.minY) / max(rect.height, 0.001))
        }
        switch self {
        case let .axial(start, end):
            return .axial(start: map(start), end: map(end))
        case let .radial(center, startRadius, endRadius, scaleY):
            let width = max(rect.width, 0.001)
            return .radial(center: map(center), startRadius: startRadius / width, endRadius: endRadius / width, scaleY: scaleY * rect.height / width)
        case let .conic(center, startAngle, endAngle):
            return .conic(center: map(center), startAngle: startAngle, endAngle: endAngle)
        }
    }
}

/// Draws a system symbol in its frame.
internal struct SymbolBehavior: NodeBehavior {

    let parts: [Symbols.Part]?

    let isResizable: Bool

    let size: CGFloat

    let color: Color.Resolved

    let gradient: GradientStyle?

    let weight: Int

    func sizeThatFits(_ proposal: ProposedViewSize, node: ViewNode) -> CGSize {
        let natural = CGSize(width: size, height: size)
        return isResizable ? proposal.replacingUnspecifiedDimensions(by: natural) : natural
    }

    func displayContent(node: ViewNode) -> DisplayList.Content? {
        guard let parts else { return nil }
        let bounds = CGRect(origin: CGPoint(x: 0, y: 0), size: node.graph.presentationFrame(of: node).size)
        return .drawing(Symbols.drawing(parts, in: bounds, color: color, gradient: gradient?.paint(in: bounds), weight: weight))
    }
}
