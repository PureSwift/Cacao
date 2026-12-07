//
//  MenuBarExtraStyle.swift
//  Cacao
//

/// How a menu bar extra shows its content.
public protocol MenuBarExtraStyle {

    var _kind: MenuBarExtraStyleKind { get }
}

/// The menu bar extra styles Cacao has.
public struct MenuBarExtraStyleKind: Hashable, Sendable {

    package enum Value: Hashable, Sendable {
        case menu
        case window
    }

    package let value: Value

    package init(_ value: Value) {
        self.value = value
    }
}

/// The default menu bar extra style: a menu.
public struct AutomaticMenuBarExtraStyle: MenuBarExtraStyle {
    public init() { }
    public var _kind: MenuBarExtraStyleKind { MenuBarExtraStyleKind(.menu) }
}

/// A menu bar extra style that shows the content's buttons as a menu.
public struct PullDownMenuBarExtraStyle: MenuBarExtraStyle {
    public init() { }
    public var _kind: MenuBarExtraStyleKind { MenuBarExtraStyleKind(.menu) }
}

/// A menu bar extra style that shows the content in a window that opens
/// under the extra, where the desktop places such windows, and closes with
/// a click elsewhere.
public struct WindowMenuBarExtraStyle: MenuBarExtraStyle {
    public init() { }
    public var _kind: MenuBarExtraStyleKind { MenuBarExtraStyleKind(.window) }
}

extension MenuBarExtraStyle where Self == AutomaticMenuBarExtraStyle {
    public static var automatic: AutomaticMenuBarExtraStyle { AutomaticMenuBarExtraStyle() }
}

extension MenuBarExtraStyle where Self == PullDownMenuBarExtraStyle {
    public static var menu: PullDownMenuBarExtraStyle { PullDownMenuBarExtraStyle() }
}

extension MenuBarExtraStyle where Self == WindowMenuBarExtraStyle {
    public static var window: WindowMenuBarExtraStyle { WindowMenuBarExtraStyle() }
}
