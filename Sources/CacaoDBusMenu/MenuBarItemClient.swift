//
//  MenuBarItemClient.swift
//  CacaoDBusMenu
//

public import DBus

/// An app's status item in Cacao's menu bar, over the desktop's own
/// interface. See ``MenuBarItemInterface``.
///
/// The item is served on the app's connection and registered with the menu
/// bar, and again whenever a menu bar starts. Its menu, if it has one, is a
/// ``DBusMenuExporter`` on the same connection, at the path the item names.
///
/// Ask ``isHostAvailable(on:)`` first: with no menu bar that hosts these,
/// an app shows an `org.kde.StatusNotifierItem` instead.
public actor MenuBarItemClient {

    /// Hears a click on the item that didn't open its menu.
    public typealias ClickHandler = @Sendable (MenuBarItemClick) async -> Void

    public nonisolated let connection: DBusConnection

    /// Where the item is served.
    public nonisolated let path: DBusObjectPath

    /// The item, as last shown.
    public private(set) var item: MenuBarItem

    /// Whether the item is on the bus.
    public private(set) var isExported = false

    private let onClick: ClickHandler

    private var following: Task<Void, Never>?

    public init(
        connection: DBusConnection,
        path: DBusObjectPath = MenuBarItemInterface.defaultItemPath,
        item: MenuBarItem,
        onClick: @escaping ClickHandler = { _ in }
    ) {
        self.connection = connection
        self.path = path
        self.item = item
        self.onClick = onClick
    }

    deinit {
        following?.cancel()
    }

    /// Whether a menu bar that hosts these items is on the bus.
    public static func isHostAvailable(on connection: DBusConnection) async -> Bool {
        (try? await connection.nameHasOwner(MenuBarItemInterface.hostName)) ?? false
    }

    // MARK: Showing

    /// Serves the item and registers it with the menu bar, now and whenever
    /// a menu bar starts.
    public func show() async {
        guard !isExported else { return }
        isExported = true
        await connection.export(DBusExportedObject([makeInterface()]), at: path)
        if let owners = try? await connection.signals(matching: .nameOwnerChanged(name: MenuBarItemInterface.hostName)) {
            following = Task { [weak self] in
                for await signal in owners {
                    // (name, old owner, new owner): a new owner is a new bar.
                    guard signal.arguments.count == 3, let owner = signal.arguments[2].stringValue, !owner.isEmpty else { continue }
                    await self?.register()
                }
            }
        }
        await register()
    }

    /// Shows the item as it is now.
    public func update(_ item: MenuBarItem) async {
        guard item != self.item else { return }
        self.item = item
        guard isExported else { return }
        let signal = DBusMessage.Signal(path: path, interface: MenuBarItemInterface.itemInterface, name: MenuBarItemInterface.changed)
        try? await connection.emit(signal, arguments: [])
    }

    /// Takes the item off the bar and off the bus.
    public func remove() async {
        guard isExported else { return }
        isExported = false
        following?.cancel()
        following = nil
        _ = try? await call(MenuBarItemInterface.unregister)
        await connection.unexport(at: path)
    }

    /// Asks the bar to open the item's menu under it.
    public func showMenu() async throws {
        try await call(MenuBarItemInterface.showMenu)
    }

    // MARK: The bus

    private func register() async {
        _ = try? await call(MenuBarItemInterface.register)
    }

    private func call(_ method: DBusMember) async throws {
        _ = try await connection.callMethod(
            destination: MenuBarItemInterface.hostName,
            path: MenuBarItemInterface.hostPath,
            interface: MenuBarItemInterface.hostInterface,
            method: method,
            arguments: [.objectPath(path)]
        )
    }

    private func clicked(_ click: MenuBarItemClick) async {
        await onClick(click)
    }

    private func value(of property: String) -> DBusMessageArgument? {
        item.properties.first { $0.name == property }?.value
    }

    private func makeInterface() -> DBusInterfaceImplementation {
        DBusInterfaceImplementation(
            name: MenuBarItemInterface.itemInterface,
            methods: [
                .init(name: MenuBarItemInterface.clicked, inputSignature: MenuBarItemClick.signature,
                      inputNames: ["button", "modifiers", "x", "y", "width", "height"]) { [weak self] call in
                    guard let click = MenuBarItemClick(arguments: call.arguments) else {
                        throw DBusError(name: .invalidArguments, message: "Not a click")
                    }
                    // Answered at once: what the app does about a click may
                    // take as long as it likes.
                    Task { await self?.clicked(click) }
                    return []
                },
            ],
            properties: item.properties.map { property in
                .init(name: property.name, type: property.type) { [weak self] in
                    await self?.value(of: property.name) ?? property.value
                }
            },
            signals: [
                .init(name: MenuBarItemInterface.changed),
            ]
        )
    }
}
