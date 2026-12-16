import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Measures insertion positions using the engine that draws a host's text.
@MainActor
public protocol TextMeasurementService {
    /// Uses the same proposal (in points) as the text's drawing rectangle.
    func measure(_ text: ResolvedText, in proposal: ProposedViewSize) -> TextMeasurement
}

/// Text geometry in points, relative to the drawing rectangle's top-left.
///
/// Offsets count Unicode scalars in `ResolvedText.string`, from zero through
/// `string.unicodeScalars.count`; they are neither UTF-8/UTF-16 nor grapheme
/// offsets. Convert legacy byte offsets by decoding the prefix in its source
/// encoding and counting its Unicode scalars. Do not normalize the string
/// between conversion, measurement and drawing.
public struct TextMeasurement: Equatable, Sendable {
    public let lines: [Line]

    public init(lines: [Line]) {
        self.lines = lines
    }

    public struct Boundary: Equatable, Sendable {
        public let offset: Int
        public let x: CGFloat

        public init(offset: Int, x: CGFloat) {
            self.offset = offset
            self.x = x
        }
    }

    /// Text that is selected as a whole, and the space it takes on its line:
    /// a character, several drawn as one, or what an ellipsis hides.
    public struct Cluster: Equatable, Sendable {
        /// The scalars it shows.
        public let range: Range<Int>
        /// Its left edge.
        public let minX: CGFloat
        /// Its right edge.
        public let maxX: CGFloat
        /// Whether its text starts at its right edge.
        public let isRightToLeft: Bool

        public init(range: Range<Int>, minX: CGFloat, maxX: CGFloat, isRightToLeft: Bool = false) {
            self.range = range
            self.minX = minX
            self.maxX = maxX
            self.isRightToLeft = isRightToLeft
        }
    }

    public struct Line: Equatable, Sendable {
        /// Includes the visible glyph width; trailing spaces may extend beyond it.
        public let frame: CGRect
        /// Baseline y coordinate relative to the text rectangle.
        public let baseline: CGFloat
        /// Visible insertion positions, ordered by drawing order. Hidden text
        /// has no positions. An ellipsis bridges its adjacent source offsets.
        public let boundaries: [Boundary]
        /// The scalars the line shows. The newline or space it broke at is in
        /// no line's range. Where a word is broken, one line's range ends
        /// where the next one's starts.
        public let range: Range<Int>

        private let storedClusters: [Cluster]?

        /// The line's text from left to right. An offset has one position in
        /// `boundaries`, but where the direction changes it's at the edges
        /// of two clusters that are apart.
        public var clusters: [Cluster] {
            storedClusters ?? zip(boundaries, boundaries.dropFirst()).compactMap { left, right in
                guard left.offset != right.offset else { return nil }
                return Cluster(
                    range: min(left.offset, right.offset)..<max(left.offset, right.offset),
                    minX: min(left.x, right.x),
                    maxX: max(left.x, right.x),
                    isRightToLeft: left.offset > right.offset
                )
            }
        }

        /// Without a range, it's the one the boundaries cover. Without
        /// clusters, there's one between each two boundaries.
        public init(
            frame: CGRect,
            baseline: CGFloat,
            boundaries: [Boundary],
            range: Range<Int>? = nil,
            clusters: [Cluster]? = nil
        ) {
            self.frame = frame
            self.baseline = baseline
            self.boundaries = boundaries
            let offsets = boundaries.lazy.map(\.offset)
            self.range = range ?? (offsets.min() ?? 0)..<(offsets.max() ?? 0)
            self.storedClusters = clusters
        }

        /// Returns nil for an offset not represented on this line.
        public func xPosition(for offset: Int) -> CGFloat? {
            boundaries.first { $0.offset == offset }?.x
        }

        /// The offset at the nearer edge of the text at `x`, or of the text
        /// nearest it. Ties choose the one drawn first.
        public func offset(nearestX x: CGFloat) -> Int? {
            var nearest: (cluster: Cluster, distance: CGFloat)?
            for cluster in clusters {
                let distance = max(cluster.minX - x, x - cluster.maxX, 0)
                if distance < nearest?.distance ?? .infinity {
                    nearest = (cluster, distance)
                }
            }
            guard let cluster = nearest?.cluster else { return boundaries.first?.offset }
            let isLeft = x - cluster.minX <= cluster.maxX - x
            return isLeft == cluster.isRightToLeft ? cluster.range.upperBound : cluster.range.lowerBound
        }
    }

    /// At a soft wrap an offset can occur on both lines; the later line wins.
    /// Offsets hidden by truncation, or outside the source, return nil.
    public func caretRect(for offset: Int) -> CGRect? {
        for line in lines.reversed() {
            if let x = line.xPosition(for: offset) {
                return CGRect(x: x, y: line.frame.minY, width: 0, height: line.frame.height)
            }
        }
        return nil
    }

    /// The rectangles of a range of text, from the top line to the bottom one
    /// and from left to right. A line has more than one where text of both
    /// directions is selected in part. A selected line break with no selected
    /// text before it on its line has a rectangle without width.
    public func selectionRects(for range: Range<Int>) -> [CGRect] {
        guard !range.isEmpty else { return [] }
        var rects: [CGRect] = []
        for (index, line) in lines.enumerated() {
            func rect(_ minX: CGFloat, _ maxX: CGFloat) -> CGRect {
                CGRect(x: minX, y: line.frame.minY, width: maxX - minX, height: line.frame.height)
            }
            if line.range.overlaps(range) {
                var span: (minX: CGFloat, maxX: CGFloat)?
                for cluster in line.clusters where cluster.range.overlaps(range) {
                    if let last = span, cluster.minX - last.maxX < 0.01 {
                        span = (last.minX, max(last.maxX, cluster.maxX))
                    } else {
                        if let span { rects.append(rect(span.minX, span.maxX)) }
                        span = (cluster.minX, cluster.maxX)
                    }
                }
                if let span { rects.append(rect(span.minX, span.maxX)) }
            } else if range.contains(line.range.upperBound),
                      index + 1 < lines.count,
                      lines[index + 1].range.lowerBound > line.range.upperBound,
                      let x = line.xPosition(for: line.range.upperBound) {
                rects.append(rect(x, x))
            }
        }
        return rects
    }

    /// The line nearest `y`, or the earlier of two as near.
    package func lineIndex(nearestY y: CGFloat) -> Int? {
        func distance(_ line: Line) -> CGFloat {
            max(line.frame.minY - y, y - line.frame.maxY, 0)
        }
        return lines.indices.min {
            let a = distance(lines[$0]), b = distance(lines[$1])
            return a == b ? $0 < $1 : a < b
        }
    }

    /// Finds the nearest line vertically, then the nearer edge of the text at
    /// that x on it. Outside points clamp to visible positions. Ties choose
    /// the earlier line and the text drawn first. Newline and discarded wrap
    /// spaces map to line ends.
    public func offset(nearest point: CGPoint) -> Int? {
        lineIndex(nearestY: point.y).flatMap { lines[$0].offset(nearestX: point.x) }
    }
}
