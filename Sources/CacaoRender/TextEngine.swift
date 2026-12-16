//
//  TextEngine.swift
//  CacaoRender
//
//  Created by Alsey Coleman Miller on 11/13/26.
//

import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Measures and lays out text.
///
/// The host provides one backed by real fonts; `FixedTextEngine` gives
/// deterministic metrics for tests.
@MainActor
public protocol TextEngine {

    /// Lays out text for a proposed size: wrapping to the proposed width
    /// (or not at all when it's unspecified), and showing as many lines as
    /// fit the proposed height and the line limit, at least one.
    func layout(_ text: ResolvedText, in proposal: ProposedViewSize) -> TextLayout

    /// Where the text of each line is, laid out as `layout` does. Empty text
    /// has a line, which the caret is on.
    func measure(_ text: ResolvedText, in proposal: ProposedViewSize) -> TextMeasurement
}

/// The size and lines of laid out text.
public struct TextLayout: Equatable, Sendable {

    public var size: CGSize

    /// The distance from the top to the first line's baseline.
    public var firstBaseline: CGFloat

    /// The distance from the top to the last line's baseline.
    public var lastBaseline: CGFloat

    /// The text of each line.
    public var lines: [String]

    public init(size: CGSize, firstBaseline: CGFloat, lastBaseline: CGFloat, lines: [String]) {
        self.size = size
        self.firstBaseline = firstBaseline
        self.lastBaseline = lastBaseline
        self.lines = lines
    }
}

/// A text engine with fixed metrics: every character is the same width,
/// a fraction of its font size, and lines are a fixed multiple of it.
public struct FixedTextEngine: TextEngine {

    /// A character's width as a fraction of its font size.
    public var characterWidth: CGFloat

    /// A line's height as a multiple of the largest font size.
    public var lineHeight: CGFloat

    /// The baseline's distance from the top of a line, as a fraction of the
    /// largest font size.
    public var ascent: CGFloat

    public init(characterWidth: CGFloat = 0.5, lineHeight: CGFloat = 1.2, ascent: CGFloat = 0.95) {
        self.characterWidth = characterWidth
        self.lineHeight = lineHeight
        self.ascent = ascent
    }

    /// Text broken into lines, parts of `string`.
    private struct Arrangement {
        var string: String
        var lines: [Substring]
        /// Whether the last line is cut, and ends in an ellipsis.
        var isTruncated = false
        var fontSize: CGFloat
        var advance: CGFloat
        var lineHeight: CGFloat
        var pitch: CGFloat

        func width(_ line: Substring) -> CGFloat {
            CGFloat(line.count) * advance
        }

        func isTruncated(_ index: Int) -> Bool {
            isTruncated && index == lines.count - 1
        }
    }

    private func arrange(_ text: ResolvedText, in proposal: ProposedViewSize) -> Arrangement {
        let fontSize = text.runs.map(\.font.size).max() ?? 0
        let lineHeight = fontSize * self.lineHeight
        var arrangement = Arrangement(
            string: text.string,
            lines: [],
            fontSize: fontSize,
            advance: fontSize * characterWidth + (text.runs.map(\.tracking).max() ?? 0),
            lineHeight: lineHeight,
            pitch: lineHeight + text.lineSpacing
        )
        let string = arrangement.string
        let advance = arrangement.advance
        guard fontSize > 0 else {
            arrangement.lines = [string[...]]
            return arrangement
        }
        let maxWidth = proposal.width ?? .infinity

        // Greedy word wrapping, breaking words that don't fit on a line.
        var lines: [Substring] = []
        for paragraph in string.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = paragraph.prefix(0)
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: false) {
                // Spaces are kept at the start of a paragraph, and dropped
                // where a line breaks.
                let isWrapped = line.isEmpty && line.startIndex != paragraph.startIndex
                let candidate = isWrapped ? word : paragraph[line.startIndex..<word.endIndex]
                if arrangement.width(candidate) <= maxWidth {
                    line = candidate
                    continue
                }
                if !line.isEmpty {
                    lines.append(line)
                }
                // Break a word wider than a line into pieces that fit.
                var rest = word
                let perLine = maxWidth.isFinite ? max(1, Int(maxWidth / advance)) : .max
                while arrangement.width(rest) > maxWidth, rest.count > perLine {
                    let end = rest.index(rest.startIndex, offsetBy: perLine)
                    lines.append(rest[rest.startIndex..<end])
                    rest = rest[end...]
                }
                line = rest
            }
            lines.append(line)
        }

        var maxLines = text.lineLimit ?? .max
        if let height = proposal.height, height.isFinite {
            maxLines = min(maxLines, max(1, Int(((height + text.lineSpacing) / arrangement.pitch).rounded(.down))))
        }
        if lines.count > maxLines {
            lines = Array(lines.prefix(maxLines))
            // The last line ends in an ellipsis, in the space it had.
            let last = lines[lines.count - 1]
            let fits = maxWidth.isFinite ? max(Int(maxWidth / advance) - 1, 0) : max(last.count - 1, 0)
            lines[lines.count - 1] = last.prefix(fits)
            arrangement.isTruncated = true
        }
        arrangement.lines = lines
        return arrangement
    }

    public func layout(_ text: ResolvedText, in proposal: ProposedViewSize) -> TextLayout {
        let arrangement = arrange(text, in: proposal)
        let fontSize = arrangement.fontSize
        guard !arrangement.string.isEmpty, fontSize > 0 else {
            return TextLayout(size: .zero, firstBaseline: 0, lastBaseline: 0, lines: [])
        }
        let advance = arrangement.advance
        let maxWidth = proposal.width ?? .infinity
        let lines = arrangement.lines.enumerated().map { index, line in
            arrangement.isTruncated(index) ? line + "\u{2026}" : line
        }
        let measured = lines.map { min(arrangement.width($0), maxWidth) }.max() ?? 0
        let lineWidth = max(measured, min(advance, maxWidth == .infinity ? advance : maxWidth))
        return TextLayout(
            size: CGSize(width: lineWidth, height: CGFloat(lines.count) * arrangement.pitch - text.lineSpacing),
            firstBaseline: fontSize * ascent,
            lastBaseline: CGFloat(lines.count - 1) * arrangement.pitch + fontSize * ascent,
            lines: lines.map(String.init)
        )
    }

    /// Characters are measured whole: there's no position within one.
    public func measure(_ text: ResolvedText, in proposal: ProposedViewSize) -> TextMeasurement {
        let arrangement = arrange(text, in: proposal)
        let string = arrangement.string
        let advance = arrangement.advance
        let widths = arrangement.lines.enumerated().map { index, line in
            arrangement.width(line) + (arrangement.isTruncated(index) ? advance : 0)
        }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? widths.max() ?? 0
        // Lines are in order, so offsets are counted from the last one.
        var counted = (index: string.startIndex, offset: 0)
        return TextMeasurement(lines: arrangement.lines.enumerated().map { index, line in
            counted.offset += string.unicodeScalars.distance(from: counted.index, to: line.startIndex)
            counted.index = line.startIndex
            let start = counted.offset
            let origin: CGFloat = switch text.alignment {
            case .leading: 0
            case .center: (width - widths[index]) / 2
            case .trailing: width - widths[index]
            }
            var offset = start
            var boundaries = [TextMeasurement.Boundary(offset: start, x: origin)]
            for (position, character) in line.enumerated() {
                offset += character.unicodeScalars.count
                boundaries.append(.init(offset: offset, x: origin + CGFloat(position + 1) * advance))
            }
            if arrangement.isTruncated(index) {
                // Only the edges of the hidden text can be selected.
                offset = string.unicodeScalars.count
                boundaries.append(.init(offset: offset, x: origin + widths[index]))
            }
            let top = CGFloat(index) * arrangement.pitch
            return TextMeasurement.Line(
                frame: CGRect(x: origin, y: top, width: widths[index], height: arrangement.lineHeight),
                baseline: top + arrangement.fontSize * ascent,
                boundaries: boundaries,
                range: start..<offset
            )
        })
    }
}
