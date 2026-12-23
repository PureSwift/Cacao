//
//  CacaoGlyphs.swift
//  CacaoSymbols
//
//  Created by Alsey Coleman Miller on 11/13/26.
//

import Foundation

extension SystemSymbols {

    private static let unit = SymbolRect.unit

    private static func point(_ x: Double, _ y: Double) -> SymbolPoint { SymbolPoint(x: x, y: y) }

    static func lines(_ points: [(Double, Double)], closed: Bool = false) -> SymbolPath {
        SymbolPath { path in
            path.addLines(points.map { point($0.0, $0.1) })
            if closed { path.closeSubpath() }
        }
    }

    /// An arc around a center, in turns clockwise from the top.
    private static func arc(center: SymbolPoint, radius: Double, from start: Double, to end: Double, path: inout SymbolPath, move: Bool = true) {
        let steps = max(Int(abs(end - start) * 64), 2)
        for step in 0...steps {
            let turn = start + (end - start) * Double(step) / Double(steps)
            let angle = turn * 2 * .pi - .pi / 2
            let p = point(center.x + radius * cos(angle), center.y + radius * sin(angle))
            if step == 0 && move { path.move(to: p) } else { path.addLine(to: p) }
        }
    }

    private static func star() -> SymbolPath {
        SymbolPath { path in
            for index in 0..<10 {
                let angle = Double(index) * .pi / 5 - .pi / 2
                let radius: Double = index % 2 == 0 ? 0.5 : 0.22
                let p = point(0.5 + radius * cos(angle), 0.54 + radius * sin(angle))
                if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        }
    }

    private static func heart() -> SymbolPath {
        SymbolPath { path in
            path.move(to: point(0.5, 0.9))
            path.addCurve(to: point(0.05, 0.35), control1: point(0.2, 0.68), control2: point(0.05, 0.55))
            path.addCurve(to: point(0.5, 0.22), control1: point(0.05, 0.08), control2: point(0.4, 0.05))
            path.addCurve(to: point(0.95, 0.35), control1: point(0.6, 0.05), control2: point(0.95, 0.08))
            path.addCurve(to: point(0.5, 0.9), control1: point(0.95, 0.55), control2: point(0.8, 0.68))
            path.closeSubpath()
        }
    }

    private static func gear(filled: Bool) -> [SymbolPart] {
        let outline = SymbolPath { path in
            let teeth = 8
            for index in 0..<(teeth * 4) {
                let angle = Double(index) / Double(teeth * 4) * 2 * .pi
                let radius: Double = (index % 4 == 1 || index % 4 == 2) ? 0.48 : 0.38
                let p = point(0.5 + radius * cos(angle), 0.5 + radius * sin(angle))
                if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        }
        let hole = SymbolPath(ellipseIn: SymbolRect(x: 0.36, y: 0.36, width: 0.28, height: 0.28))
        return [SymbolPart(path: outline, isFilled: filled), SymbolPart(path: hole, isFilled: false, isKnockout: filled)]
    }

    /// Cacao's own glyphs, outlined or filled, for names without a Phosphor
    /// drawing.
    static func ownGlyph(_ name: String, filled: Bool) -> [SymbolPart]? {
        func stroke(_ path: SymbolPath) -> [SymbolPart] { [SymbolPart(path: path, isFilled: false)] }
        func shape(_ path: SymbolPath) -> [SymbolPart] { [SymbolPart(path: path, isFilled: filled)] }
        switch name {
        case "chevron.left", "chevron.backward":
            return stroke(lines([(0.68, 0.12), (0.3, 0.5), (0.68, 0.88)]))
        case "chevron.right", "chevron.forward":
            return stroke(lines([(0.32, 0.12), (0.7, 0.5), (0.32, 0.88)]))
        case "chevron.up":
            return stroke(lines([(0.12, 0.68), (0.5, 0.3), (0.88, 0.68)]))
        case "chevron.down":
            return stroke(lines([(0.12, 0.32), (0.5, 0.7), (0.88, 0.32)]))
        case "plus":
            return stroke(SymbolPath { $0.addLines([point(0.5, 0.1), point(0.5, 0.9)]); $0.addLines([point(0.1, 0.5), point(0.9, 0.5)]) })
        case "minus":
            return stroke(lines([(0.1, 0.5), (0.9, 0.5)]))
        case "xmark", "multiply":
            return stroke(SymbolPath { $0.addLines([point(0.18, 0.18), point(0.82, 0.82)]); $0.addLines([point(0.82, 0.18), point(0.18, 0.82)]) })
        case "checkmark":
            return stroke(lines([(0.12, 0.55), (0.4, 0.82), (0.88, 0.2)]))
        case "circle":
            return shape(SymbolPath(ellipseIn: unit.insetBy(dx: 0.06, dy: 0.06)))
        case "square":
            return shape(SymbolPath(roundedRect: unit.insetBy(dx: 0.08, dy: 0.08), cornerRadius: 0.14))
        case "star":
            return shape(star())
        case "heart":
            return shape(heart())
        case "magnifyingglass":
            return stroke(SymbolPath { path in
                path.addEllipse(in: SymbolRect(x: 0.08, y: 0.08, width: 0.56, height: 0.56))
                path.addLines([point(0.56, 0.56), point(0.9, 0.9)])
            })
        case "gear", "gearshape":
            return gear(filled: filled)
        case "house":
            return shape(lines([(0.5, 0.08), (0.92, 0.48), (0.8, 0.48), (0.8, 0.9), (0.2, 0.9), (0.2, 0.48), (0.08, 0.48)], closed: true))
        case "person":
            return [
                SymbolPart(path: SymbolPath(ellipseIn: SymbolRect(x: 0.3, y: 0.06, width: 0.4, height: 0.4)), isFilled: filled),
                SymbolPart(path: SymbolPath { path in
                    path.move(to: point(0.1, 0.94))
                    path.addCurve(to: point(0.9, 0.94), control1: point(0.1, 0.5), control2: point(0.9, 0.5))
                    path.closeSubpath()
                }, isFilled: filled),
            ]
        case "trash":
            return [
                SymbolPart(path: lines([(0.08, 0.2), (0.92, 0.2)]), isFilled: false),
                SymbolPart(path: lines([(0.36, 0.2), (0.4, 0.08), (0.6, 0.08), (0.64, 0.2)]), isFilled: false),
                SymbolPart(path: lines([(0.18, 0.2), (0.24, 0.92), (0.76, 0.92), (0.82, 0.2)], closed: true), isFilled: filled),
            ]
        case "folder":
            return shape(lines([(0.06, 0.18), (0.4, 0.18), (0.48, 0.3), (0.94, 0.3), (0.94, 0.86), (0.06, 0.86)], closed: true))
        case "doc":
            return shape(lines([(0.18, 0.06), (0.6, 0.06), (0.84, 0.3), (0.84, 0.94), (0.18, 0.94)], closed: true))
        case "envelope":
            return [
                SymbolPart(path: SymbolPath(roundedRect: SymbolRect(x: 0.06, y: 0.2, width: 0.88, height: 0.6), cornerRadius: 0.08), isFilled: filled),
                SymbolPart(path: lines([(0.08, 0.24), (0.5, 0.56), (0.92, 0.24)]), isFilled: false, isKnockout: filled),
            ]
        case "bell":
            return shape(SymbolPath { path in
                path.move(to: point(0.12, 0.76))
                path.addLine(to: point(0.22, 0.6))
                path.addCurve(to: point(0.5, 0.1), control1: point(0.22, 0.25), control2: point(0.32, 0.1))
                path.addCurve(to: point(0.78, 0.6), control1: point(0.68, 0.1), control2: point(0.78, 0.25))
                path.addLine(to: point(0.88, 0.76))
                path.closeSubpath()
                path.addEllipse(in: SymbolRect(x: 0.4, y: 0.8, width: 0.2, height: 0.14))
            })
        case "info":
            return [
                SymbolPart(path: SymbolPath(ellipseIn: SymbolRect(x: 0.42, y: 0.08, width: 0.16, height: 0.16)), isFilled: true),
                SymbolPart(path: lines([(0.5, 0.38), (0.5, 0.92)]), isFilled: false),
            ]
        case "exclamationmark":
            return [
                SymbolPart(path: lines([(0.5, 0.08), (0.5, 0.62)]), isFilled: false),
                SymbolPart(path: SymbolPath(ellipseIn: SymbolRect(x: 0.42, y: 0.78, width: 0.16, height: 0.16)), isFilled: true),
            ]
        case "questionmark":
            return [
                SymbolPart(path: SymbolPath { path in
                    arc(center: point(0.5, 0.32), radius: 0.22, from: -0.25, to: 0.3, path: &path)
                    path.addLine(to: point(0.5, 0.6))
                    path.addLine(to: point(0.5, 0.68))
                }, isFilled: false),
                SymbolPart(path: SymbolPath(ellipseIn: SymbolRect(x: 0.42, y: 0.8, width: 0.16, height: 0.16)), isFilled: true),
            ]
        case "exclamationmark.triangle":
            return [
                SymbolPart(path: lines([(0.5, 0.06), (0.96, 0.9), (0.04, 0.9)], closed: true), isFilled: filled),
                SymbolPart(path: lines([(0.5, 0.36), (0.5, 0.62)]), isFilled: false, isKnockout: filled),
                SymbolPart(path: SymbolPath(ellipseIn: SymbolRect(x: 0.45, y: 0.7, width: 0.1, height: 0.1)), isFilled: true, isKnockout: filled),
            ]
        case "ellipsis":
            return [SymbolPart(path: SymbolPath { path in
                for x in [0.1, 0.42, 0.74] as [Double] {
                    path.addEllipse(in: SymbolRect(x: x, y: 0.42, width: 0.16, height: 0.16))
                }
            }, isFilled: true)]
        case "line.3.horizontal", "line.horizontal.3":
            return stroke(SymbolPath { path in
                for y in [0.2, 0.5, 0.8] as [Double] { path.addLines([point(0.1, y), point(0.9, y)]) }
            })
        case "list.bullet":
            return [
                SymbolPart(path: SymbolPath { path in
                    for y in [0.2, 0.5, 0.8] as [Double] { path.addEllipse(in: SymbolRect(x: 0.06, y: y - 0.06, width: 0.12, height: 0.12)) }
                }, isFilled: true),
                SymbolPart(path: SymbolPath { path in
                    for y in [0.2, 0.5, 0.8] as [Double] { path.addLines([point(0.32, y), point(0.94, y)]) }
                }, isFilled: false),
            ]
        case "arrow.left", "arrow.backward":
            return stroke(SymbolPath { $0.addLines([point(0.9, 0.5), point(0.1, 0.5)]); $0.addLines([point(0.42, 0.18), point(0.1, 0.5), point(0.42, 0.82)]) })
        case "arrow.right", "arrow.forward":
            return stroke(SymbolPath { $0.addLines([point(0.1, 0.5), point(0.9, 0.5)]); $0.addLines([point(0.58, 0.18), point(0.9, 0.5), point(0.58, 0.82)]) })
        case "arrow.up":
            return stroke(SymbolPath { $0.addLines([point(0.5, 0.9), point(0.5, 0.1)]); $0.addLines([point(0.18, 0.42), point(0.5, 0.1), point(0.82, 0.42)]) })
        case "arrow.down":
            return stroke(SymbolPath { $0.addLines([point(0.5, 0.1), point(0.5, 0.9)]); $0.addLines([point(0.18, 0.58), point(0.5, 0.9), point(0.82, 0.58)]) })
        case "arrow.clockwise", "arrow.counterclockwise":
            let clockwise = name == "arrow.clockwise"
            return stroke(SymbolPath { path in
                arc(center: point(0.5, 0.54), radius: 0.36, from: clockwise ? 0.08 : -0.08, to: clockwise ? 0.9 : -0.9, path: &path)
                let tip = clockwise ? point(0.62, 0.2) : point(0.38, 0.2)
                path.addLines([point(tip.x + (clockwise ? -0.16 : 0.16), 0.06), tip, point(tip.x + (clockwise ? -0.14 : 0.14), 0.34)])
            })
        case "play":
            return shape(lines([(0.18, 0.08), (0.9, 0.5), (0.18, 0.92)], closed: true))
        case "pause":
            return shape(SymbolPath { $0.addRect(SymbolRect(x: 0.18, y: 0.1, width: 0.22, height: 0.8)); $0.addRect(SymbolRect(x: 0.6, y: 0.1, width: 0.22, height: 0.8)) })
        case "stop":
            return shape(SymbolPath(roundedRect: SymbolRect(x: 0.14, y: 0.14, width: 0.72, height: 0.72), cornerRadius: 0.08))
        case "sidebar.left", "sidebar.right":
            let x: Double = name == "sidebar.left" ? 0.38 : 0.62
            return [
                SymbolPart(path: SymbolPath(roundedRect: SymbolRect(x: 0.06, y: 0.16, width: 0.88, height: 0.68), cornerRadius: 0.12), isFilled: false),
                SymbolPart(path: lines([(x, 0.16), (x, 0.84)]), isFilled: false),
            ]
        case "square.and.arrow.up":
            return [
                SymbolPart(path: lines([(0.32, 0.36), (0.16, 0.36), (0.16, 0.94), (0.84, 0.94), (0.84, 0.36), (0.68, 0.36)]), isFilled: false),
                SymbolPart(path: SymbolPath { $0.addLines([point(0.5, 0.62), point(0.5, 0.06)]); $0.addLines([point(0.3, 0.24), point(0.5, 0.06), point(0.7, 0.24)]) }, isFilled: false),
            ]
        case "calendar":
            return [
                SymbolPart(path: SymbolPath(roundedRect: SymbolRect(x: 0.06, y: 0.12, width: 0.88, height: 0.8), cornerRadius: 0.1), isFilled: filled),
                SymbolPart(path: lines([(0.06, 0.34), (0.94, 0.34)]), isFilled: false, isKnockout: filled),
            ]
        case "clock":
            return [
                SymbolPart(path: SymbolPath(ellipseIn: unit.insetBy(dx: 0.06, dy: 0.06)), isFilled: filled),
                SymbolPart(path: lines([(0.5, 0.22), (0.5, 0.5), (0.7, 0.62)]), isFilled: false, isKnockout: filled),
            ]
        case "pencil":
            return shape(lines([(0.72, 0.08), (0.92, 0.28), (0.32, 0.88), (0.08, 0.92), (0.12, 0.68)], closed: true))
        case "photo":
            return [
                SymbolPart(path: SymbolPath(roundedRect: SymbolRect(x: 0.06, y: 0.14, width: 0.88, height: 0.72), cornerRadius: 0.08), isFilled: filled),
                SymbolPart(path: lines([(0.12, 0.8), (0.4, 0.46), (0.6, 0.66), (0.72, 0.54), (0.88, 0.8)]), isFilled: false, isKnockout: filled),
            ]
        case "globe":
            return stroke(SymbolPath { path in
                path.addEllipse(in: unit.insetBy(dx: 0.06, dy: 0.06))
                path.addEllipse(in: SymbolRect(x: 0.3, y: 0.06, width: 0.4, height: 0.88))
                path.addLines([point(0.06, 0.5), point(0.94, 0.5)])
            })
        case "lock":
            return [
                SymbolPart(path: SymbolPath(roundedRect: SymbolRect(x: 0.14, y: 0.44, width: 0.72, height: 0.5), cornerRadius: 0.08), isFilled: filled),
                SymbolPart(path: SymbolPath { path in
                    path.move(to: point(0.28, 0.44))
                    path.addLine(to: point(0.28, 0.3))
                    arc(center: point(0.5, 0.3), radius: 0.22, from: -0.25, to: 0.25, path: &path, move: false)
                    path.addLine(to: point(0.72, 0.44))
                }, isFilled: false),
            ]
        case "sun.max":
            return [
                SymbolPart(path: SymbolPath(ellipseIn: SymbolRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)), isFilled: filled),
                SymbolPart(path: SymbolPath { path in
                    for index in 0..<8 {
                        let angle = Double(index) * .pi / 4
                        let (c, s) = (cos(angle), sin(angle))
                        path.addLines([point(0.5 + 0.32 * c, 0.5 + 0.32 * s), point(0.5 + 0.46 * c, 0.5 + 0.46 * s)])
                    }
                }, isFilled: false),
            ]
        case "moon":
            // A crescent opening to the trailing side.
            return shape(SymbolPath { path in
                arc(center: point(0.5, 0.5), radius: 0.42, from: 0, to: -0.5, path: &path)
                path.addQuadCurve(to: point(0.5, 0.08), control: point(0.22, 0.5))
                path.closeSubpath()
            })
        case "bolt":
            return shape(lines([(0.58, 0.04), (0.18, 0.56), (0.48, 0.56), (0.4, 0.96), (0.82, 0.42), (0.52, 0.42)], closed: true))
        case "cart":
            return [
                SymbolPart(path: lines([(0.04, 0.14), (0.18, 0.14), (0.3, 0.66), (0.84, 0.66), (0.94, 0.3), (0.24, 0.3)]), isFilled: false),
                SymbolPart(path: SymbolPath { $0.addEllipse(in: SymbolRect(x: 0.28, y: 0.76, width: 0.14, height: 0.14)); $0.addEllipse(in: SymbolRect(x: 0.7, y: 0.76, width: 0.14, height: 0.14)) }, isFilled: true),
            ]
        case "tray":
            return stroke(lines([(0.06, 0.56), (0.06, 0.88), (0.94, 0.88), (0.94, 0.56), (0.66, 0.56), (0.6, 0.68), (0.4, 0.68), (0.34, 0.56), (0.06, 0.56)]))
        case "paperplane":
            return shape(lines([(0.06, 0.46), (0.94, 0.08), (0.62, 0.94), (0.46, 0.58)], closed: true))
        case "bookmark":
            return shape(lines([(0.2, 0.06), (0.8, 0.06), (0.8, 0.94), (0.5, 0.7), (0.2, 0.94)], closed: true))
        case "tag":
            return shape(lines([(0.06, 0.08), (0.5, 0.08), (0.94, 0.52), (0.52, 0.94), (0.06, 0.5)], closed: true))
        case "flag":
            return [
                SymbolPart(path: lines([(0.14, 0.94), (0.14, 0.08)]), isFilled: false),
                SymbolPart(path: lines([(0.14, 0.1), (0.86, 0.1), (0.72, 0.32), (0.86, 0.54), (0.14, 0.54)], closed: true), isFilled: filled),
            ]
        case "eye":
            return [
                SymbolPart(path: SymbolPath { path in
                    path.move(to: point(0.04, 0.5))
                    path.addQuadCurve(to: point(0.96, 0.5), control: point(0.5, -0.1))
                    path.addQuadCurve(to: point(0.04, 0.5), control: point(0.5, 1.1))
                    path.closeSubpath()
                }, isFilled: filled),
                SymbolPart(path: SymbolPath(ellipseIn: SymbolRect(x: 0.36, y: 0.36, width: 0.28, height: 0.28)), isFilled: true, isKnockout: filled),
            ]
        default:
            return nil
        }
    }
}
