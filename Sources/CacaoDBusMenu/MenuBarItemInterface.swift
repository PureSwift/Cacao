//
//  MenuBarItemInterface.swift
//  CacaoDBusMenu
//

public import DBus

/// The desktop's own interface for status items, between an app and Cacao's
/// menu bar, on the session bus.
///
/// `org.kde.StatusNotifierItem` gives a panel an icon's name or pixels at
/// the sizes the panel likes, and a click the item can't place anything
/// against. Here the app draws the item itself, as wide as it needs, and
/// each click tells it where the item is on the screen, so a window of its
/// own can open right under it. An app uses this where the menu bar offers
/// it and StatusNotifierItem elsewhere.
///
/// The menu bar owns ``hostName`` and serves ``hostInterface`` at
/// ``hostPath``:
///
/// - `Register(o item)`: the caller serves ``itemInterface`` at `item`. The
///   item stays until `Unregister(o item)` or until the caller leaves the
///   bus.
/// - `ShowMenu(o item)`: opens the item's menu under it, as a click on an
///   item that opens its menu does.
///
/// The app serves ``itemInterface`` at a path of its choosing:
///
/// - Properties: `Identifier` (s), `Title` (s), `ToolTip` (s), `Image` (ay,
///   a PNG, or empty), `ImageScale` (d, the image's pixels per point),
///   `ImageIsTemplate` (b, drawn in the bar's text color from its alpha),
///   `Visible` (b), `Menu` (o, a `com.canonical.dbusmenu` object of the same
///   connection, or `/` for none) and `OpensMenu` (b, a click opens the
///   menu instead of being sent).
/// - `Clicked(u button, u modifiers, i x, i y, i width, i height)`: the item
///   was clicked with a button (1 primary, 2 secondary, 3 middle) while
///   modifiers were held (1 shift, 2 control, 4 option, 8 command); the
///   rectangle is the item's, in points from the top left of the screens.
/// - `Changed()`, a signal: the properties are to be read again.
public enum MenuBarItemInterface {

    /// The name the menu bar owns.
    public static let hostName = DBusBusName(rawValue: "org.pureswift.Cacao.StatusItems")!

    public static let hostPath = DBusObjectPath(rawValue: "/org/pureswift/Cacao/StatusItems")!

    public static let hostInterface = DBusInterface(rawValue: "org.pureswift.Cacao.StatusItems1")!

    /// What an app's item serves.
    public static let itemInterface = DBusInterface(rawValue: "org.pureswift.Cacao.StatusItem1")!

    /// Where an app with one item serves it.
    public static let defaultItemPath = DBusObjectPath(rawValue: "/org/pureswift/Cacao/StatusItem")!

    static let register = DBusMember(rawValue: "Register")!
    static let unregister = DBusMember(rawValue: "Unregister")!
    static let showMenu = DBusMember(rawValue: "ShowMenu")!
    static let clicked = DBusMember(rawValue: "Clicked")!
    static let changed = DBusMember(rawValue: "Changed")!

    static let noMenu = DBusObjectPath(rawValue: "/")!
}
