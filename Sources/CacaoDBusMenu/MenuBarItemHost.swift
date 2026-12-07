//
//  MenuBarItemHost.swift
//  CacaoDBusMenu
//

public import DBus

/// The menu bar's side of the desktop's own status items: owns the name
/// apps register with, reads their items and follows their changes. See
/// ``MenuBarItemInterface``.
public actor MenuBarItemHost {

    /// An app's item, as registered.
    public struct Entry: Identifiable, Equatable, Sendable {

        /// The app's connection and the item's path, run together.
        public var id: String {
            owner.rawValue + path.rawValue
        }

        /// The app's unique name on the bus.
        public let owner: DBusBusName

        public let path: DBusObjectPath

        public var item: MenuBarItem
    }

    public nonisolated let connection: DBusConnection

    /// The items, in the order they registered.
    public private(set) var entries: [Entry] = []

    /// The items, whenever one comes, goes or changes.
    public nonisolated let changes: AsyncStream<[Entry]>

    /// Items whose apps asked for their menus to be opened.
    public nonisolated let menuRequests: AsyncStream<Entry.ID>

    private let changesContinuation: AsyncStream<[Entry]>.Continuation

    private let menuContinuation: AsyncStream<Entry.ID>.Continuation

    private var following: [Task<Void, Never>] = []

    private var isStarted = false

    public init(connection: DBusConnection) {
        self.connection = connection
        (changes, changesContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        (menuRequests, menuContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(8))
    }

    deinit {
        following.forEach { $0.cancel() }
        changesContinuation.finish()
        menuContinuation.finish()
    }

    // MARK: Hosting

    /// Takes the host's name and serves it.
    ///
    /// - Throws: If another menu bar has the name, or the bus is gone.
    public func start() async throws {
        guard !isStarted else { return }
        let itemSignals = try await connection.signals(matching: .signal(
            interface: MenuBarItemInterface.itemInterface, member: MenuBarItemInterface.changed))
        let ownerSignals = try await connection.signals(matching: .nameOwnerChanged())
        await connection.export(DBusExportedObject([makeInterface()]), at: MenuBarItemInterface.hostPath)
        let result = try await connection.requestName(MenuBarItemInterface.hostName)
        guard result == .primaryOwner || result == .alreadyOwner else {
            await connection.unexport(at: MenuBarItemInterface.hostPath)
            throw DBusError(name: .fileExists,
                            message: "Another menu bar hosts status items")
        }
        isStarted = true
        following = [
            Task { [weak self] in
                for await signal in itemSignals {
                    guard let owner = signal.sender, let path = signal.path else { continue }
                    await self?.read(owner: owner, path: path, adding: false)
                }
            },
            Task { [weak self] in
                for await signal in ownerSignals {
                    // (name, old owner, new owner): an empty new owner is gone.
                    guard signal.arguments.count == 3, let name = signal.arguments[0].stringValue,
                          signal.arguments[2].stringValue == "" else { continue }
                    await self?.ownerLeft(name)
                }
            },
        ]
    }

    /// Gives the name up and forgets the items.
    public func stop() async {
        guard isStarted else { return }
        isStarted = false
        following.forEach { $0.cancel() }
        following = []
        _ = try? await connection.releaseName(MenuBarItemInterface.hostName)
        await connection.unexport(at: MenuBarItemInterface.hostPath)
        entries = []
        changesContinuation.yield([])
    }

    /// Tells an item's app it was clicked.
    public func click(_ id: Entry.ID, _ click: MenuBarItemClick) async {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        _ = try? await connection.callMethod(
            destination: entry.owner,
            path: entry.path,
            interface: MenuBarItemInterface.itemInterface,
            method: MenuBarItemInterface.clicked,
            arguments: click.arguments
        )
    }

    // MARK: Items

    /// Reads an item's properties: a registered one's again, or a new one's.
    private func read(owner: DBusBusName, path: DBusObjectPath, adding: Bool) async {
        guard adding || entries.contains(where: { $0.owner == owner && $0.path == path }) else { return }
        guard let properties = try? await connection.getAllProperties(
            destination: owner, path: path, interface: MenuBarItemInterface.itemInterface) else { return }
        let entry = Entry(owner: owner, path: path, item: MenuBarItem(properties: properties))
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            guard entries[index] != entry else { return }
            entries[index] = entry
        } else if adding {
            entries.append(entry)
        } else {
            // Unregistered while it was read.
            return
        }
        changesContinuation.yield(entries)
    }

    private func remove(owner: DBusBusName, path: DBusObjectPath) {
        let count = entries.count
        entries.removeAll { $0.owner == owner && $0.path == path }
        if entries.count != count { changesContinuation.yield(entries) }
    }

    private func ownerLeft(_ name: String) {
        let count = entries.count
        entries.removeAll { $0.owner.rawValue == name }
        if entries.count != count { changesContinuation.yield(entries) }
    }

    /// An app asked for its item's menu: the item is read first, as the
    /// menu may be one it only just said it has.
    private func requestMenu(owner: DBusBusName, path: DBusObjectPath) async {
        await read(owner: owner, path: path, adding: false)
        guard let entry = entries.first(where: { $0.owner == owner && $0.path == path }) else { return }
        menuContinuation.yield(entry.id)
    }

    // MARK: The interface

    /// The caller and the item it named.
    private static func item(of call: DBusMethodCall) throws -> (owner: DBusBusName, path: DBusObjectPath) {
        guard let owner = call.sender, case let .objectPath(path)? = call.arguments.first else {
            throw DBusError(name: .invalidArguments, message: "Not an item")
        }
        return (owner, path)
    }

    private func makeInterface() -> DBusInterfaceImplementation {
        let path = DBusSignature(rawValue: "o")!
        return DBusInterfaceImplementation(
            name: MenuBarItemInterface.hostInterface,
            methods: [
                .init(name: MenuBarItemInterface.register, inputSignature: path, inputNames: ["item"]) { [weak self] call in
                    let item = try Self.item(of: call)
                    await self?.read(owner: item.owner, path: item.path, adding: true)
                    return []
                },
                .init(name: MenuBarItemInterface.unregister, inputSignature: path, inputNames: ["item"]) { [weak self] call in
                    let item = try Self.item(of: call)
                    await self?.remove(owner: item.owner, path: item.path)
                    return []
                },
                .init(name: MenuBarItemInterface.showMenu, inputSignature: path, inputNames: ["item"]) { [weak self] call in
                    let item = try Self.item(of: call)
                    await self?.requestMenu(owner: item.owner, path: item.path)
                    return []
                },
            ]
        )
    }
}
