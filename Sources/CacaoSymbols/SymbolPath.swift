//
//  SymbolPath.swift
//  CacaoSymbols
//
//  Created by Alsey Coleman Miller on 12/23/26.
//

/// A point in a symbol's unit square, where x grows to the right and y
/// grows down.
public struct SymbolPoint: Hashable, Sendable {

    /// The horizontal position, from 0 at the left edge to 1 at the right.
    public var x: Double

    /// The vertical position, from 0 at the top edge to 1 at the bottom.
    public var y: Double

    /// A point at a horizontal and vertical position.
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A rectangle in a symbol's unit square.
public struct SymbolRect: Hashable, Sendable {

    /// The rectangle's left edge.
    public var x: Double

    /// The rectangle's top edge.
    public var y: Double

    /// The rectangle's width.
    public var width: Double

    /// The rectangle's height.
    public var height: Double

    /// A rectangle at a position, with a size.
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// The whole unit square.
    public static let unit = SymbolRect(x: 0, y: 0, width: 1, height: 1)

    /// The rectangle made smaller by an inset on each side.
    public func insetBy(dx: Double, dy: Double) -> SymbolRect {
        SymbolRect(x: x + dx, y: y + dy, width: width - 2 * dx, height: height - 2 * dy)
    }
}

/// The outline of one part of a symbol: subpaths of lines and Bézier
/// curves, in the symbol's unit square.
public struct SymbolPath: Hashable, Sendable {

    /// One step of a path.
    public enum Element: Hashable, Sendable {

        /// Starts a new subpath at a point.
        case move(to: SymbolPoint)

        /// A straight line from the current point.
        case line(to: SymbolPoint)

        /// A quadratic Bézier curve from the current point, with one control
        /// point.
        case quadCurve(to: SymbolPoint, control: SymbolPoint)

        /// A cubic Bézier curve from the current point, with two control
        /// points.
        case curve(to: SymbolPoint, control1: SymbolPoint, control2: SymbolPoint)

        /// Closes the current subpath with a line back to its start.
        case closeSubpath
    }

    /// The path's steps, in drawing order.
    public private(set) var elements: [Element]

    /// An empty path.
    public init() {
        elements = []
    }

    /// A path built by a closure.
    public init(_ build: (inout SymbolPath) -> Void) {
        self.init()
        build(&self)
    }

    /// A path of an ellipse that fills a rectangle.
    public init(ellipseIn rect: SymbolRect) {
        self.init()
        addEllipse(in: rect)
    }

    /// A path of a rectangle with rounded corners.
    public init(roundedRect rect: SymbolRect, cornerRadius: Double) {
        self.init()
        addRoundedRect(in: rect, cornerRadius: cornerRadius)
    }

    /// Whether the path has no steps.
    public var isEmpty: Bool { elements.isEmpty }

    // MARK: Building

    /// Starts a new subpath at a point.
    public mutating func move(to point: SymbolPoint) {
        elements.append(.move(to: point))
    }

    /// Adds a straight line from the current point.
    public mutating func addLine(to point: SymbolPoint) {
        elements.append(.line(to: point))
    }

    /// Adds a quadratic Bézier curve from the current point.
    public mutating func addQuadCurve(to point: SymbolPoint, control: SymbolPoint) {
        elements.append(.quadCurve(to: point, control: control))
    }

    /// Adds a cubic Bézier curve from the current point.
    public mutating func addCurve(to point: SymbolPoint, control1: SymbolPoint, control2: SymbolPoint) {
        elements.append(.curve(to: point, control1: control1, control2: control2))
    }

    /// Closes the current subpath.
    public mutating func closeSubpath() {
        elements.append(.closeSubpath)
    }

    /// Adds a subpath of connected lines through the points.
    public mutating func addLines(_ points: [SymbolPoint]) {
        guard let first = points.first else { return }
        move(to: first)
        points.dropFirst().forEach { addLine(to: $0) }
    }

    /// Adds a closed rectangle, clockwise from its top left corner.
    public mutating func addRect(_ rect: SymbolRect) {
        addLines([
            SymbolPoint(x: rect.x, y: rect.y), SymbolPoint(x: rect.x + rect.width, y: rect.y),
            SymbolPoint(x: rect.x + rect.width, y: rect.y + rect.height), SymbolPoint(x: rect.x, y: rect.y + rect.height),
        ])
        closeSubpath()
    }

    /// How far along a quarter circle's tangents its cubic Bézier control
    /// points sit, as a fraction of the radius.
    private static let quarterCircleControl = 0.5522847498

    /// Adds a closed ellipse that fills a rectangle: four cubic curves,
    /// starting at its rightmost point.
    public mutating func addEllipse(in rect: SymbolRect) {
        let (rx, ry) = (rect.width / 2, rect.height / 2)
        let (cx, cy) = (rect.x + rx, rect.y + ry)
        let (ox, oy) = (rx * Self.quarterCircleControl, ry * Self.quarterCircleControl)
        func p(_ x: Double, _ y: Double) -> SymbolPoint { SymbolPoint(x: x, y: y) }
        move(to: p(cx + rx, cy))
        addCurve(to: p(cx, cy + ry), control1: p(cx + rx, cy + oy), control2: p(cx + ox, cy + ry))
        addCurve(to: p(cx - rx, cy), control1: p(cx - ox, cy + ry), control2: p(cx - rx, cy + oy))
        addCurve(to: p(cx, cy - ry), control1: p(cx - rx, cy - oy), control2: p(cx - ox, cy - ry))
        addCurve(to: p(cx + rx, cy), control1: p(cx + ox, cy - ry), control2: p(cx + rx, cy - oy))
        closeSubpath()
    }

    /// Adds a closed rectangle with rounded corners of a radius. Along each
    /// side the radius is at most half that side, so the corners of a long,
    /// thin rectangle with a large radius are quarter ellipses.
    public mutating func addRoundedRect(in rect: SymbolRect, cornerRadius: Double) {
        let rx = min(max(cornerRadius, 0), rect.width / 2)
        let ry = min(max(cornerRadius, 0), rect.height / 2)
        guard rx > 0, ry > 0 else {
            addRect(rect)
            return
        }
        let (ox, oy) = (rx * Self.quarterCircleControl, ry * Self.quarterCircleControl)
        let (minX, minY, maxX, maxY) = (rect.x, rect.y, rect.x + rect.width, rect.y + rect.height)
        func p(_ x: Double, _ y: Double) -> SymbolPoint { SymbolPoint(x: x, y: y) }
        move(to: p(minX + rx, minY))
        addLine(to: p(maxX - rx, minY))
        addCurve(to: p(maxX, minY + ry), control1: p(maxX - rx + ox, minY), control2: p(maxX, minY + ry - oy))
        addLine(to: p(maxX, maxY - ry))
        addCurve(to: p(maxX - rx, maxY), control1: p(maxX, maxY - ry + oy), control2: p(maxX - rx + ox, maxY))
        addLine(to: p(minX + rx, maxY))
        addCurve(to: p(minX, maxY - ry), control1: p(minX + rx - ox, maxY), control2: p(minX, maxY - ry + oy))
        addLine(to: p(minX, minY + ry))
        addCurve(to: p(minX + rx, minY), control1: p(minX, minY + ry - oy), control2: p(minX + rx - ox, minY))
        closeSubpath()
    }

    // MARK: Geometry

    /// The path with every point, control points included, moved by a
    /// function.
    public func mapPoints(_ transform: (SymbolPoint) -> SymbolPoint) -> SymbolPath {
        var path = SymbolPath()
        path.elements = elements.map { element in
            switch element {
            case let .move(to): .move(to: transform(to))
            case let .line(to): .line(to: transform(to))
            case let .quadCurve(to, control): .quadCurve(to: transform(to), control: transform(control))
            case let .curve(to, control1, control2): .curve(to: transform(to), control1: transform(control1), control2: transform(control2))
            case .closeSubpath: .closeSubpath
            }
        }
        return path
    }

    /// The path scaled by a factor about the unit square's center.
    public func scaledAboutCenter(by factor: Double) -> SymbolPath {
        mapPoints { SymbolPoint(x: 0.5 + ($0.x - 0.5) * factor, y: 0.5 + ($0.y - 0.5) * factor) }
    }

    /// The smallest rectangle holding every point of the path, control
    /// points included, or nil for an empty path.
    public var bounds: SymbolRect? {
        var points: [SymbolPoint] = []
        for element in elements {
            switch element {
            case let .move(to), let .line(to): points.append(to)
            case let .quadCurve(to, control): points += [to, control]
            case let .curve(to, control1, control2): points += [to, control1, control2]
            case .closeSubpath: break
            }
        }
        guard let first = points.first else { return nil }
        var (minX, minY, maxX, maxY) = (first.x, first.y, first.x, first.y)
        for point in points.dropFirst() {
            minX = min(minX, point.x)
            minY = min(minY, point.y)
            maxX = max(maxX, point.x)
            maxY = max(maxY, point.y)
        }
        return SymbolRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
