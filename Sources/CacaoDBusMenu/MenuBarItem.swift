//
//  MenuBarItem.swift
//  CacaoDBusMenu
//

public import DBus

/// What the menu bar shows of an app's status item. See
/// ``MenuBarItemInterface``.
public struct MenuBarItem: Equatable, Sendable {

    /// A picture the app drew of the item.
    public struct Image: Equatable, Sendable {

        /// A PNG.
        public var png: [UInt8]

        /// Its pixels per point.
        public var scale: Double

        /// Whether only its alpha counts, drawn in the bar's text color, as
        /// a Mac's template image is.
        public var isTemplate: Bool

        public init(png: [UInt8], scale: Double = 1, isTemplate: Bool = false) {
            self.png = png
            self.scale = scale
            self.isTemplate = isTemplate
        }
    }

    /// The app's name for the item.
    public var identifier: String

    /// Shown after the image, or alone.
    public var title: String

    public var toolTip: String

    /// Shown at its own size: the item is as wide as it and the title.
    public var image: Image?

    public var isVisible: Bool

    /// The item's `com.canonical.dbusmenu` menu, on the app's connection.
    public var menu: DBusObjectPath?

    /// Whether a click opens the menu, rather than being sent to the app.
    public var opensMenu: Bool

    public init(
        identifier: String,
        title: String = "",
        toolTip: String = "",
        image: Image? = nil,
        isVisible: Bool = true,
        menu: DBusObjectPath? = nil,
        opensMenu: Bool = false
    ) {
        self.identifier = identifier
        self.title = title
        self.toolTip = toolTip
        self.image = image
        self.isVisible = isVisible
        self.menu = menu
        self.opensMenu = opensMenu
    }
}

/// A click on a status item in the menu bar.
public struct MenuBarItemClick: Equatable, Sendable {

    public enum Button: UInt32, Sendable {
        case primary = 1
        case secondary = 2
        case middle = 3
    }

    /// The keys held during a click.
    public struct Modifiers: OptionSet, Sendable {

        public var rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let shift = Modifiers(rawValue: 1)
        public static let control = Modifiers(rawValue: 2)
        public static let option = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    /// Where the item is, in points from the top left of the screens.
    public struct Frame: Equatable, Sendable {

        public var x: Int32
        public var y: Int32
        public var width: Int32
        public var height: Int32

        public init(x: Int32, y: Int32, width: Int32, height: Int32) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public var button: Button

    public var modifiers: Modifiers

    /// The item's rectangle on the screen, for what opens under it.
    public var frame: Frame

    public init(button: Button = .primary, modifiers: Modifiers = [], frame: Frame) {
        self.button = button
        self.modifiers = modifiers
        self.frame = frame
    }
}

// MARK: - On the bus

extension MenuBarItem {

    /// The item's properties, as `GetAll` gives them.
    var properties: [(name: String, type: DBusSignature.ValueType, value: DBusMessageArgument)] {
        [
            ("Identifier", .string, .string(identifier)),
            ("Title", .string, .string(title)),
            ("ToolTip", .string, .string(toolTip)),
            ("Image", .array(.byte), .array(DBusMessageArgument.Array(type: .byte, (image?.png ?? []).map { .byte($0) })!)),
            ("ImageScale", .double, .double(image?.scale ?? 1)),
            ("ImageIsTemplate", .boolean, .boolean(image?.isTemplate ?? false)),
            ("Visible", .boolean, .boolean(isVisible)),
            ("Menu", .objectPath, .objectPath(menu ?? MenuBarItemInterface.noMenu)),
            ("OpensMenu", .boolean, .boolean(opensMenu)),
        ]
    }

    /// The item properties read from the bus describe; what's missing is as
    /// a new item's.
    init(properties: [String: DBusMessageArgument]) {
        self.init(identifier: properties["Identifier"]?.stringValue ?? "")
        title = properties["Title"]?.stringValue ?? ""
        toolTip = properties["ToolTip"]?.stringValue ?? ""
        if case let .array(bytes)? = properties["Image"], !bytes.isEmpty {
            let png = bytes.compactMap { element -> UInt8? in
                guard case let .byte(byte) = element else { return nil }
                return byte
            }
            var scale = 1.0
            if case let .double(value)? = properties["ImageScale"], value > 0 { scale = value }
            var isTemplate = false
            if case let .boolean(value)? = properties["ImageIsTemplate"] { isTemplate = value }
            image = Image(png: png, scale: scale, isTemplate: isTemplate)
        }
        if case let .boolean(value)? = properties["Visible"] { isVisible = value }
        if case let .objectPath(path)? = properties["Menu"], path != MenuBarItemInterface.noMenu { menu = path }
        if case let .boolean(value)? = properties["OpensMenu"] { opensMenu = value }
    }
}

extension MenuBarItemClick {

    static let signature = DBusSignature(rawValue: "uuiiii")!

    var arguments: [DBusMessageArgument] {
        [
            .uint32(button.rawValue), .uint32(modifiers.rawValue),
            .int32(frame.x), .int32(frame.y), .int32(frame.width), .int32(frame.height),
        ]
    }

    init?(arguments: [DBusMessageArgument]) {
        guard arguments.count == 6,
              case let .uint32(button) = arguments[0], let button = Button(rawValue: button),
              case let .uint32(modifiers) = arguments[1],
              case let .int32(x) = arguments[2], case let .int32(y) = arguments[3],
              case let .int32(width) = arguments[4], case let .int32(height) = arguments[5]
        else { return nil }
        self.init(button: button, modifiers: Modifiers(rawValue: modifiers), frame: Frame(x: x, y: y, width: width, height: height))
    }
}
