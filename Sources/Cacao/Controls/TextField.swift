//
//  TextField.swift
//  Cacao
//
//  Created by Alsey Coleman Miller on 11/13/26.
//

import CacaoRender
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// MARK: - Views

/// A control that displays an editable text interface.
public struct TextField<Label: View>: View {

    internal let text: Binding<String>

    internal let prompt: Text?

    internal let label: Label

    internal let axis: Axis

    public var body: some View {
        _TextInput(
            text: text,
            placeholder: prompt ?? (label as? Text),
            isSecure: false,
            isMultiline: axis == .vertical,
            fillsHeight: false
        )
    }
}

extension TextField where Label == Text {

    /// Creates a text field with a text label generated from a localized
    /// title string.
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text? = nil) {
        self.text = text
        self.prompt = prompt
        self.label = Text(titleKey)
        self.axis = .horizontal
    }

    /// Creates a text field with a text label generated from a title string.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text? = nil) {
        self.text = text
        self.prompt = prompt
        self.label = Text(title)
        self.axis = .horizontal
    }

    /// Creates a text field with a preferred axis: vertical text fields
    /// wrap and grow with their text.
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, axis: Axis) {
        self.text = text
        self.prompt = nil
        self.label = Text(titleKey)
        self.axis = axis
    }
}

extension TextField {

    /// Creates a text field with a prompt and a custom label.
    public init(text: Binding<String>, prompt: Text? = nil, @ViewBuilder label: () -> Label) {
        self.text = text
        self.prompt = prompt
        self.label = label()
        self.axis = .horizontal
    }
}

/// A control into which people securely enter private text.
public struct SecureField<Label: View>: View {

    internal let text: Binding<String>

    internal let prompt: Text?

    internal let label: Label

    public var body: some View {
        _TextInput(text: text, placeholder: prompt ?? (label as? Text), isSecure: true, isMultiline: false, fillsHeight: false)
    }
}

extension SecureField where Label == Text {

    /// Creates a secure field with a prompt generated from a localized
    /// title string.
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text? = nil) {
        self.text = text
        self.prompt = prompt
        self.label = Text(titleKey)
    }

    /// Creates a secure field with a prompt generated from a title string.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text? = nil) {
        self.text = text
        self.prompt = prompt
        self.label = Text(title)
    }
}

/// A view that can display and edit long-form text.
public struct TextEditor: View {

    internal let text: Binding<String>

    /// Creates a plain text editor.
    public init(text: Binding<String>) {
        self.text = text
    }

    public var body: some View {
        _TextInput(text: text, placeholder: nil, isSecure: false, isMultiline: true, fillsHeight: true)
            .textFieldStyle(.plain)
    }
}

// MARK: - Styles

/// The styles of text fields.
public struct TextFieldStyleKind: Equatable, Sendable {
    internal let name: String
    static let roundedBorder = TextFieldStyleKind(name: "roundedBorder")
    static let plain = TextFieldStyleKind(name: "plain")
}

/// A text field style.
public protocol TextFieldStyle {
    var _kind: TextFieldStyleKind { get }
}

/// The default text field style: a rounded border.
public struct DefaultTextFieldStyle: TextFieldStyle {
    public init() { }
    public var _kind: TextFieldStyleKind { .roundedBorder }
}

/// A text field style with a rounded border.
public struct RoundedBorderTextFieldStyle: TextFieldStyle {
    public init() { }
    public var _kind: TextFieldStyleKind { .roundedBorder }
}

/// A text field style with no decoration.
public struct PlainTextFieldStyle: TextFieldStyle {
    public init() { }
    public var _kind: TextFieldStyleKind { .plain }
}

extension TextFieldStyle where Self == DefaultTextFieldStyle {
    public static var automatic: DefaultTextFieldStyle { DefaultTextFieldStyle() }
}

extension TextFieldStyle where Self == RoundedBorderTextFieldStyle {
    public static var roundedBorder: RoundedBorderTextFieldStyle { RoundedBorderTextFieldStyle() }
}

extension TextFieldStyle where Self == PlainTextFieldStyle {
    public static var plain: PlainTextFieldStyle { PlainTextFieldStyle() }
}

private struct TextFieldStyleKey: EnvironmentKey {
    static let defaultValue = TextFieldStyleKind.roundedBorder
}

extension EnvironmentValues {

    internal var textFieldStyle: TextFieldStyleKind {
        get { self[TextFieldStyleKey.self] }
        set { self[TextFieldStyleKey.self] = newValue }
    }
}

extension View {

    /// Sets the style for text fields within this view.
    public func textFieldStyle<S: TextFieldStyle>(_ style: S) -> some View {
        environment(\.textFieldStyle, style._kind)
    }
}

// MARK: - Editor

/// The editing state of a text input: its selection and scroll position.
@MainActor
internal final class TextEditorState {

    /// The selected range of Unicode scalars; empty for a caret.
    var selection: Range<Int> = 0..<0

    /// The end of the selection that moves when extending it.
    var anchor = 0

    var isFocused = false

    /// How far the text is scrolled to keep the caret in view.
    var scroll = CGPoint.zero

    /// The width of the last layout, for vertical caret movement.
    var width: CGFloat = 0

    /// The end of the selection that moves: the caret.
    var head = 0

    var caret: Int {
        head
    }

    /// Whether a caret where a word is broken across lines shows at the start
    /// of the second line, instead of at the end of the first.
    var isAtLineStart = false

    /// The last measurements, newest first, so moving the caret or blinking
    /// doesn't measure again. Layout can propose one width and place another.
    private var measurements: [(text: ResolvedText, width: CGFloat?, measurement: TextMeasurement)] = []

    func measurement(of text: ResolvedText, width: CGFloat?, engine: any TextEngine) -> TextMeasurement {
        if let known = measurements.first(where: { $0.width == width && $0.text == text }) {
            return known.measurement
        }
        let measurement = engine.measure(text, in: ProposedViewSize(width: width, height: nil))
        measurements = [(text, width, measurement)] + measurements.filter { $0.text == text }.prefix(1)
        return measurement
    }

    /// When the caret last moved, from which it blinks.
    var blinkStart: Double = 0

    /// Text and selections to go back to, and forward again.
    var undoStack: [(text: String, selection: Range<Int>)] = []

    var redoStack: [(text: String, selection: Range<Int>)] = []

    /// Whether the last edit was typing at the caret, which further typing
    /// joins in one undo step.
    var isTyping = false

    func select(_ index: Int, extending: Bool, isAtLineStart: Bool = false) {
        head = index
        self.isAtLineStart = isAtLineStart
        if extending {
            selection = min(anchor, index)..<max(anchor, index)
        } else {
            anchor = index
            selection = index..<index
        }
    }
}

/// The text a text input lays out: the text itself, or bullets.
@MainActor
internal struct TextInputContent {

    let resolved: ResolvedText

    let engine: any TextEngine

    let isMultiline: Bool

    let state: TextEditorState

    /// Where the text is when drawn in an area of a width: wrapped to it and
    /// aligned in it in an editor, and on one line in a field.
    func measurement(width: CGFloat) -> TextMeasurement {
        state.measurement(of: resolved, width: isMultiline ? max(width, 1) : nil, engine: engine)
    }

    /// The line and position of the caret before `index`.
    func position(of index: Int, isAtLineStart: Bool, in measurement: TextMeasurement) -> (line: Int, x: CGFloat) {
        let lines = measurement.lines
        guard !lines.isEmpty else { return (0, 0) }
        var line = lines.firstIndex { index <= $0.range.upperBound } ?? lines.count - 1
        if isAtLineStart, line + 1 < lines.count, lines[line + 1].range.lowerBound == index {
            line += 1
        } else if index < lines[line].range.lowerBound, line > 0 {
            // In the spaces a line broke at: the end of that line.
            line -= 1
        }
        if let x = lines[line].xPosition(for: index) {
            return (line, x)
        }
        // Within a character, or past the line: the last position before.
        let before = lines[line].boundaries.filter { $0.offset < index }.max { $0.offset < $1.offset }
        return (line, (before ?? lines[line].boundaries.first)?.x ?? 0)
    }

    /// The caret's rectangle in an area of a width. Spaces at the end of a
    /// wrapped line can be past the area, which the caret stays in.
    func caretRect(width: CGFloat, in measurement: TextMeasurement) -> CGRect {
        let position = position(of: state.caret, isAtLineStart: state.isAtLineStart, in: measurement)
        let x = isMultiline ? max(0, min(position.x, width - Self.caretWidth)) : position.x
        let line = measurement.lines.indices.contains(position.line) ? measurement.lines[position.line].frame : .zero
        return CGRect(x: x, y: line.minY, width: Self.caretWidth, height: line.height)
    }

    static let caretWidth: CGFloat = 1.5

    /// The scalar index nearest a position on a line, and whether the caret
    /// shows at the line's start there.
    func index(atX x: CGFloat, line: Int, in measurement: TextMeasurement) -> (index: Int, isAtLineStart: Bool) {
        guard measurement.lines.indices.contains(line) else { return (0, false) }
        let line = measurement.lines[line]
        let index = line.offset(nearestX: x) ?? line.range.lowerBound
        return (index, index == line.range.lowerBound)
    }

    /// The scalar index nearest a point in the text's coordinate space.
    func index(at point: CGPoint, in measurement: TextMeasurement) -> (index: Int, isAtLineStart: Bool) {
        index(atX: point.x, line: measurement.lineIndex(nearestY: point.y) ?? 0, in: measurement)
    }
}

extension TextMeasurement {

    /// The leftmost and rightmost positions, with the spaces at lines' ends.
    internal var horizontalExtent: (minX: CGFloat, maxX: CGFloat) {
        var extent: (minX: CGFloat, maxX: CGFloat) = (0, 0)
        for line in lines {
            for boundary in line.boundaries {
                extent = (min(extent.minX, boundary.x), max(extent.maxX, boundary.x))
            }
        }
        return extent
    }
}

// MARK: - Text input view

/// The editable text of text fields and editors: its decoration, text,
/// selection and caret, with keyboard and pointer editing.
internal struct _TextInput: View, PrimitiveView {

    let text: Binding<String>

    let placeholder: Text?

    let isSecure: Bool

    let isMultiline: Bool

    let fillsHeight: Bool

    typealias Body = Never

    static func state(of node: ViewNode) -> TextEditorState {
        if let state = node.dynamicStorage["editor"] as? TextEditorState {
            return state
        }
        let state = TextEditorState()
        node.dynamicStorage["editor"] = state
        return state
    }

    func resolve(in context: ResolveContext) -> Resolution {
        let node = context.node
        let environment = context.environment
        let state = Self.state(of: node)
        let string = text.wrappedValue
        let count = string.unicodeScalars.count
        state.selection = min(state.selection.lowerBound, count)..<min(state.selection.upperBound, count)
        state.anchor = min(state.anchor, count)
        state.head = min(state.head, count)
        let displayed = isSecure ? String(repeating: "•", count: count) : string
        let style = environment.textFieldStyle
        let isEnabled = environment.isEnabled
        // All of the text is laid out, as it was typed, so each offset in it
        // has a position. A line limit only limits the field's height.
        var textEnvironment = environment
        textEnvironment.textCase = nil
        textEnvironment.lineLimit = nil
        textEnvironment.minimumScaleFactor = 1
        let resolved = Text(verbatim: displayed).resolve(in: textEnvironment)
        let content = TextInputContent(
            resolved: resolved,
            engine: context.graph.textEngine,
            isMultiline: isMultiline,
            state: state
        )
        let isDesktop = environment.usesDesktopLook && !isMultiline
        let insets = style != .roundedBorder
            ? EdgeInsets()
            : isDesktop
            ? _DesktopFieldBezel.insets(in: environment)
            : EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)

        var children: [ChildView] = []
        if style == .roundedBorder, isDesktop {
            children.append(ChildView(key: "background", view: _DesktopFieldBezel(
                isFocused: state.isFocused,
                isSearch: environment.isSearchField
            )))
        } else if style == .roundedBorder {
            let border = state.isFocused ? Color.accentColor : Color.gray.opacity(0.5)
            children.append(ChildView(key: "background", view: RoundedRectangle(cornerRadius: 6)
                .fill(Color.controlBackground(environment.colorScheme))))
            children.append(ChildView(key: "border", view: RoundedRectangle(cornerRadius: 6)
                .strokeBorder(border, lineWidth: state.isFocused ? 2 : 1)))
        }
        children.append(ChildView(key: "selection", view: _TextOverlay(kind: .selection, content: content, state: state, insets: insets)))
        if displayed.isEmpty, let placeholder {
            let color = isDesktop ? _DesktopFieldBezel.placeholderColor(in: environment) : Color.gray
            children.append(ChildView(key: "placeholder", view: placeholder.foregroundColor(color)))
        } else {
            children.append(ChildView(key: "text", view: Text(verbatim: displayed), environment: textEnvironment))
        }
        if state.isFocused {
            children.append(ChildView(key: "caret", view: _TextOverlay(kind: .caret, content: content, state: state, insets: insets)))
        }

        var attributes = NodeAttributes()
        if isEnabled {
            attributes.pointerStyle = .horizontalText
            attributes.focus = focusTarget(node: node, state: state, content: content, environment: environment)
            attributes.drag = DragHandler(
                onChanged: { [weak node] start, location, frame in
                    guard let node else { return }
                    let target = content.index(
                        at: CGPoint(
                            x: location.x - frame.minX - insets.leading + state.scroll.x,
                            y: location.y - frame.minY - insets.top + state.scroll.y
                        ),
                        in: content.measurement(width: state.width)
                    )
                    state.select(target.index, extending: start != location, isAtLineStart: target.isAtLineStart)
                    node.invalidate()
                },
                onEnded: { _, _, _ in }
            )
            attributes.contentShape = { Path($0) }
        }
        return Resolution(
            behavior: TextInputBehavior(
                content: content,
                state: state,
                insets: insets,
                isMultiline: isMultiline,
                fillsHeight: fillsHeight,
                lineLimit: environment.lineLimit
            ),
            children: children,
            attributes: attributes
        )
    }

    private func focusTarget(node: ViewNode, state: TextEditorState, content: TextInputContent, environment: EnvironmentValues) -> FocusTarget {
        let text = self.text
        let isMultiline = self.isMultiline
        let isSecure = self.isSecure
        let onSubmit = environment.onSubmit
        let graph = node.graph
        weak let weakNode = node

        @MainActor func replace(_ range: Range<Int>, with replacement: String, typing: Bool = false) {
            // Typing joins the previous typing in one undo step.
            if !(typing && state.isTyping && range.isEmpty) {
                state.undoStack.append((text.wrappedValue, state.selection))
                if state.undoStack.count > 100 { state.undoStack.removeFirst() }
            }
            state.redoStack.removeAll()
            state.isTyping = typing
            state.blinkStart = graph.time
            var scalars = Array(text.wrappedValue.unicodeScalars)
            let range = min(range.lowerBound, scalars.count)..<min(range.upperBound, scalars.count)
            let inserted = Array(replacement.unicodeScalars)
            scalars.replaceSubrange(range, with: inserted)
            let caret = range.lowerBound + inserted.count
            state.select(caret, extending: false)
            text.wrappedValue = String(String.UnicodeScalarView(scalars))
            weakNode?.invalidate()
        }

        @MainActor func move(_ index: Int, extending: Bool, isAtLineStart: Bool = false) {
            let index = TextBoundaries(text.wrappedValue).clusterStart(atOrBefore: index)
            state.select(index, extending: extending, isAtLineStart: isAtLineStart)
            state.isTyping = false
            state.blinkStart = graph.time
            weakNode?.invalidate()
        }

        /// Restores the text and selection from one stack, saving the
        /// current ones on the other.
        @MainActor func restore(from source: inout [(text: String, selection: Range<Int>)], to destination: inout [(text: String, selection: Range<Int>)]) {
            guard let entry = source.popLast() else { return }
            destination.append((text.wrappedValue, state.selection))
            state.isTyping = false
            text.wrappedValue = entry.text
            state.anchor = entry.selection.lowerBound
            state.head = entry.selection.upperBound
            state.isAtLineStart = false
            state.selection = entry.selection
            weakNode?.invalidate()
        }

        return FocusTarget(
            acceptsText: true,
            keyDown: { key, modifiers in
                let extending = modifiers.contains(.shift)
                let count = text.wrappedValue.unicodeScalars.count
                let selection = state.selection
                let measurement = content.measurement(width: state.width)
                let caret = content.position(of: state.caret, isAtLineStart: state.isAtLineStart, in: measurement)
                let line = measurement.lines.indices.contains(caret.line) ? measurement.lines[caret.line].range : 0..<count
                let boundaries = TextBoundaries(isSecure ? String(repeating: "x", count: count) : text.wrappedValue)
                let byWord = modifiers.contains(.wordMovement)
                let byLine = modifiers.contains(.lineMovement)
                switch key {
                case .left where byLine, .home:
                    move(line.lowerBound, extending: extending, isAtLineStart: true)
                case .right where byLine, .end:
                    move(line.upperBound, extending: extending)
                case .up where byLine:
                    move(0, extending: extending)
                case .down where byLine:
                    move(count, extending: extending)
                case .left:
                    if byWord {
                        move(boundaries.wordStart(before: state.caret), extending: extending)
                    } else {
                        move(selection.isEmpty || extending ? boundaries.clusterStart(before: state.caret) : selection.lowerBound, extending: extending)
                    }
                case .right:
                    if byWord {
                        move(boundaries.wordEnd(after: state.caret), extending: extending)
                    } else {
                        move(selection.isEmpty || extending ? boundaries.clusterEnd(after: state.caret) : selection.upperBound, extending: extending)
                    }
                case .character("z") where modifiers.contains(.shortcut) && modifiers.contains(.shift),
                     .character("Z") where modifiers.contains(.shortcut),
                     .character("y") where modifiers.contains(.shortcut) && !modifiers.contains(.shift):
                    restore(from: &state.redoStack, to: &state.undoStack)
                case .character("z") where modifiers.contains(.shortcut):
                    restore(from: &state.undoStack, to: &state.redoStack)
                case .up, .down:
                    guard isMultiline else {
                        move(key == .up ? 0 : count, extending: extending)
                        return true
                    }
                    let target = caret.line + (key == .up ? -1 : 1)
                    guard measurement.lines.indices.contains(target) else {
                        move(key == .up ? 0 : count, extending: extending)
                        return true
                    }
                    let (index, isAtLineStart) = content.index(atX: caret.x, line: target, in: measurement)
                    move(index, extending: extending, isAtLineStart: isAtLineStart)
                case .backspace:
                    if !selection.isEmpty {
                        replace(selection, with: "")
                    } else if state.caret > 0 {
                        let start = byWord ? boundaries.wordStart(before: state.caret)
                            : byLine ? line.lowerBound
                            : boundaries.clusterStart(before: state.caret)
                        replace(start..<state.caret, with: "")
                    }
                case .delete:
                    if !selection.isEmpty {
                        replace(selection, with: "")
                    } else if state.caret < count {
                        let end = byWord ? boundaries.wordEnd(after: state.caret) : boundaries.clusterEnd(after: state.caret)
                        replace(state.caret..<end, with: "")
                    }
                case .returnKey:
                    if isMultiline, !modifiers.contains(.shortcut) {
                        replace(selection, with: "\n")
                    } else {
                        onSubmit?.action()
                    }
                case .character("a") where modifiers.contains(.shortcut):
                    state.anchor = 0
                    state.head = count
                    state.isAtLineStart = false
                    state.selection = 0..<count
                    weakNode?.invalidate()
                case .character("c") where modifiers.contains(.shortcut):
                    guard !isSecure, !selection.isEmpty else { return true }
                    let scalars = Array(text.wrappedValue.unicodeScalars)[selection]
                    graph.clipboard?.write(String(String.UnicodeScalarView(scalars)))
                case .character("x") where modifiers.contains(.shortcut):
                    guard !isSecure, !selection.isEmpty else { return true }
                    let scalars = Array(text.wrappedValue.unicodeScalars)[selection]
                    graph.clipboard?.write(String(String.UnicodeScalarView(scalars)))
                    replace(selection, with: "")
                case .character("v") where modifiers.contains(.shortcut):
                    guard var pasted = graph.clipboard?.read() else { return true }
                    if !isMultiline {
                        pasted = pasted.replacingOccurrences(of: "\n", with: " ")
                    }
                    replace(selection, with: pasted)
                default:
                    return false
                }
                return true
            },
            insertText: { string in
                var string = string
                if !isMultiline {
                    string = string.replacingOccurrences(of: "\n", with: " ")
                }
                replace(state.selection, with: string, typing: true)
            },
            focusChanged: { isFocused in
                state.isFocused = isFocused
                state.blinkStart = graph.time
                state.isTyping = false
                if !isFocused {
                    state.select(state.caret, extending: false)
                }
                weakNode?.invalidate()
            }
        )
    }
}

/// Lays out a text input: decoration filling the frame, and the text inset
/// within it, scrolled to keep the caret visible.
internal struct TextInputBehavior: NodeBehavior {

    let content: TextInputContent

    let state: TextEditorState

    let insets: EdgeInsets

    let isMultiline: Bool

    let fillsHeight: Bool

    /// The most lines the input grows to show.
    let lineLimit: Int?

    func sizeThatFits(_ proposal: ProposedViewSize, node: ViewNode) -> CGSize {
        let proposedWidth = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        var width = proposedWidth ?? 120
        if proposedWidth == nil {
            // The text's own width: without wrapping, however it's aligned.
            let extent = state.measurement(of: content.resolved, width: nil, engine: content.engine).horizontalExtent
            width = max((extent.maxX - extent.minX).rounded(.up) + insets.horizontal + 2, width)
        }
        let lines = content.measurement(width: width - insets.horizontal).lines
        let shown = !isMultiline ? 1 : fillsHeight ? lines.count : min(lines.count, max(lineLimit ?? .max, 1))
        var height = lines.prefix(shown).last?.frame.maxY ?? 0
        height += insets.vertical
        if fillsHeight, let proposed = proposal.height, proposed.isFinite {
            height = max(height, proposed)
        }
        return CGSize(width: width, height: height)
    }

    func placeChildren(in bounds: CGRect, proposal: ProposedViewSize, node: ViewNode) {
        let inner = CGRect(
            x: bounds.minX + insets.leading,
            y: bounds.minY + insets.top,
            width: max(bounds.width - insets.horizontal, 0),
            height: max(bounds.height - insets.vertical, 0)
        )
        state.width = inner.width
        let measurement = content.measurement(width: inner.width)
        let caret = content.caretRect(width: inner.width, in: measurement)
        // Keep the caret within the visible area, and the area in the text.
        func scrolled(_ scroll: CGFloat, toShow start: CGFloat, _ end: CGFloat, length: CGFloat, within limits: ClosedRange<CGFloat>) -> CGFloat {
            let scroll = end - scroll > length + 0.01 ? end - length : min(scroll, start)
            return max(limits.lowerBound, min(scroll, limits.upperBound))
        }
        if isMultiline {
            state.scroll.x = 0
        } else {
            // Spaces at the end of right-to-left text are left of zero.
            let extent = measurement.horizontalExtent
            state.scroll.x = scrolled(
                state.scroll.x,
                toShow: caret.minX, caret.minX + 2,
                length: inner.width,
                within: extent.minX...max(extent.maxX - inner.width + 2, 0)
            )
        }
        let textHeight = measurement.lines.last?.frame.maxY ?? 0
        state.scroll.y = scrolled(
            state.scroll.y,
            toShow: caret.minY, caret.maxY,
            length: inner.height,
            within: 0...max(textHeight - inner.height, 0)
        )
        for (index, child) in node.children.enumerated() {
            guard let proxy = LayoutProxy.combining(node.layoutChildren(ofChildAt: index)) else { continue }
            switch child.key {
            case AnyHashable("background"), AnyHashable("border"):
                proxy.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            case AnyHashable("text"), AnyHashable("placeholder"):
                let proposal = ProposedViewSize(width: isMultiline ? inner.width : nil, height: nil)
                // An editor's text is as wide as its widest line, so it's
                // aligned in the area as its lines are in it.
                let space = isMultiline ? inner.width - proxy.size(in: proposal).width : 0
                let x: CGFloat = switch content.resolved.alignment {
                case .leading: 0
                case .center: space / 2
                case .trailing: space
                }
                proxy.place(
                    at: CGPoint(x: inner.minX + x - state.scroll.x, y: inner.minY - state.scroll.y),
                    proposal: proposal
                )
            default:
                proxy.place(at: inner.origin, proposal: ProposedViewSize(inner.size))
            }
        }
    }

    func displayEffect(node: ViewNode) -> DisplayList.Effect? {
        .clip(ClipEffect(path: Path(CGRect(origin: CGPoint(x: 0, y: 0), size: node.frame.size)), isRectangle: true))
    }
}

/// The caret or selection of a text input, drawn over its text area.
internal struct _TextOverlay: View, PrimitiveView {

    enum Kind {
        case caret
        case selection
    }

    let kind: Kind

    let content: TextInputContent

    let state: TextEditorState

    let insets: EdgeInsets

    /// How long the caret shows, then hides, as it blinks.
    static let blinkInterval = 0.5

    func resolve(in context: ResolveContext) -> Resolution {
        let color = kind == .caret
            ? Color.accentColor.resolve(in: context.environment)
            : Color.accentColor.opacity(0.3).resolve(in: context.environment)
        var isVisible = true
        if kind == .caret {
            // Solid after each edit or move, then blinking.
            let graph = context.node.graph
            let elapsed = max(graph.time - state.blinkStart, 0)
            let phase = Int(elapsed / Self.blinkInterval)
            isVisible = phase % 2 == 0
            graph.scheduleWakeup(context.node, after: Double(phase + 1) * Self.blinkInterval - elapsed)
        }
        return Resolution(behavior: TextOverlayBehavior(kind: kind, content: content, state: state, color: color, isVisible: isVisible))
    }

    typealias Body = Never
}

internal struct TextOverlayBehavior: NodeBehavior {

    let kind: _TextOverlay.Kind

    let content: TextInputContent

    let state: TextEditorState

    let color: Color.Resolved

    var isVisible = true

    func sizeThatFits(_ proposal: ProposedViewSize, node: ViewNode) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    func displayContent(node: ViewNode) -> DisplayList.Content? {
        guard isVisible else { return nil }
        let measurement = content.measurement(width: node.frame.width)
        var path = Path()
        switch kind {
        case .caret:
            guard state.selection.isEmpty else { return nil }
            let caret = content.caretRect(width: node.frame.width, in: measurement)
            path.addRect(caret.offsetBy(dx: -state.scroll.x, dy: -state.scroll.y))
        case .selection:
            // Selected line breaks are wide enough to see.
            for var rect in measurement.selectionRects(for: state.selection) {
                rect.size.width = max(rect.width, 4)
                path.addRect(rect.offsetBy(dx: -state.scroll.x, dy: -state.scroll.y))
            }
        }
        return path.isEmpty ? nil : .shape(ShapeContent(path: path, color: color, drawing: .fill(FillStyle())))
    }

    func hitTest(_ point: CGPoint, node: ViewNode) -> Bool {
        false
    }
}

// MARK: - Boundaries

/// Where characters (grapheme clusters) and words start and end in text,
/// as offsets in its Unicode scalars.
internal struct TextBoundaries {

    /// The scalar offset where each character starts, then the end.
    let clusters: [Int]

    /// Whether each character is part of a word.
    let isWord: [Bool]

    init(_ string: String) {
        var clusters = [0], isWord: [Bool] = []
        var offset = 0
        for character in string {
            offset += character.unicodeScalars.count
            clusters.append(offset)
            isWord.append(character.isLetter || character.isNumber || character == "_" || character == "'")
        }
        self.clusters = clusters
        self.isWord = isWord
    }

    /// The character containing or starting at an offset.
    private func cluster(at offset: Int) -> Int {
        var low = 0, high = clusters.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if clusters[middle] <= offset { low = middle } else { high = middle - 1 }
        }
        return low
    }

    func clusterStart(atOrBefore offset: Int) -> Int {
        clusters[cluster(at: max(0, min(offset, clusters.last!)))]
    }

    func clusterStart(before offset: Int) -> Int {
        let index = cluster(at: offset)
        return clusters[clusters[index] == offset ? max(index - 1, 0) : index]
    }

    func clusterEnd(after offset: Int) -> Int {
        clusters[min(cluster(at: offset) + 1, clusters.count - 1)]
    }

    /// The start of the word before an offset, skipping what isn't words.
    func wordStart(before offset: Int) -> Int {
        var index = cluster(at: offset)
        if clusters[index] == offset { index -= 1 } else if index >= isWord.count { index = isWord.count - 1 }
        while index >= 0, !isWord[index] { index -= 1 }
        while index > 0, isWord[index - 1] { index -= 1 }
        return clusters[max(index, 0)]
    }

    /// The end of the word after an offset, skipping what isn't words.
    func wordEnd(after offset: Int) -> Int {
        var index = cluster(at: offset)
        while index < isWord.count, !isWord[index] { index += 1 }
        while index < isWord.count, isWord[index] { index += 1 }
        return clusters[index]
    }
}
