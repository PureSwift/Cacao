//
//  MenuBarItemBusTests.swift
//  CacaoDBusTests
//
//  A status item served on one connection to a private bus and hosted from
//  another, as an app and the menu bar do.
//

import CacaoDBusMenu
import DBus
import Foundation
import Testing

@Suite(.enabled(if: PrivateBus.isAvailable, "Needs dbus-daemon"), .serialized)
struct MenuBarItemBusTests {

    /// What the app's side heard.
    private actor Log {

        var clicks: [MenuBarItemClick] = []

        func append(_ click: MenuBarItemClick) {
            clicks.append(click)
        }
    }

    private static let item = MenuBarItem(
        identifier: "org.example.Clock",
        title: "Tue 9",
        toolTip: "Clock",
        image: MenuBarItem.Image(png: [0x89, 0x50, 0x4E, 0x47], scale: 2, isTemplate: true)
    )

    /// A bus, a menu bar hosting items and an app with one.
    private struct Setup: @unchecked Sendable {
        let bus: PrivateBus
        let app: DBusConnection
        let bar: DBusConnection
        let host: MenuBarItemHost
        let client: MenuBarItemClient
        let log: Log

        func stop() async {
            await client.remove()
            await host.stop()
            await app.close()
            await bar.close()
            bus.stop()
        }
    }

    private func setUp(hosting: Bool = true) async throws -> Setup {
        let bus = try await PrivateBus.start()
        let app = try await DBusConnection.connect(to: bus.address)
        let bar = try await DBusConnection.connect(to: bus.address)
        let host = MenuBarItemHost(connection: bar)
        if hosting { try await host.start() }
        let log = Log()
        let client = MenuBarItemClient(connection: app, item: Self.item) { click in
            await log.append(click)
        }
        return Setup(bus: bus, app: app, bar: bar, host: host, client: client, log: log)
    }

    /// Waits for a condition the other connection brings about.
    private func eventually(_ condition: @Sendable () async -> Bool) async -> Bool {
        for _ in 0 ..< 50 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return await condition()
    }

    @Test func tellsWhetherAMenuBarHostsItems() async throws {
        let setup = try await setUp(hosting: false)
        #expect(await MenuBarItemClient.isHostAvailable(on: setup.app) == false)
        try await setup.host.start()
        #expect(await MenuBarItemClient.isHostAvailable(on: setup.app))
        await setup.stop()
    }

    @Test func showsAnItem() async throws {
        let setup = try await setUp()
        await setup.client.show()
        let entries = await setup.host.entries
        #expect(entries.map(\.item) == [Self.item])
        #expect(entries.first?.owner == (await setup.app.uniqueName))
        #expect(entries.first?.path == MenuBarItemInterface.defaultItemPath)
        await setup.stop()
    }

    @Test func followsAnItemsChanges() async throws {
        let setup = try await setUp()
        await setup.client.show()
        var changed = Self.item
        changed.title = "Tue 10"
        changed.image = nil
        changed.menu = DBusObjectPath(rawValue: "/Menu")!
        changed.opensMenu = true
        let expected = changed
        await setup.client.update(expected)
        #expect(await eventually { await setup.host.entries.map(\.item) == [expected] })
        await setup.stop()
    }

    @Test func tellsTheAppOfAClick() async throws {
        let setup = try await setUp()
        await setup.client.show()
        let id = try #require(await setup.host.entries.first?.id)
        let click = MenuBarItemClick(button: .secondary, modifiers: [.option],
                                     frame: .init(x: 1200, y: 0, width: 64, height: 28))
        await setup.host.click(id, click)
        #expect(await eventually { await setup.log.clicks == [click] })
        await setup.stop()
    }

    @Test func hearsAnAppAskForItsMenu() async throws {
        let setup = try await setUp()
        await setup.client.show()
        let id = try #require(await setup.host.entries.first?.id)
        try await setup.client.showMenu()
        var requests = setup.host.menuRequests.makeAsyncIterator()
        #expect(await requests.next() == id)
        await setup.stop()
    }

    @Test func dropsAnItemThatIsRemovedOrWhoseAppLeaves() async throws {
        let setup = try await setUp()
        await setup.client.show()
        #expect(await setup.host.entries.count == 1)
        await setup.client.remove()
        #expect(await setup.host.entries.isEmpty)

        let second = try await DBusConnection.connect(to: setup.bus.address)
        let client = MenuBarItemClient(connection: second, item: Self.item)
        await client.show()
        #expect(await setup.host.entries.count == 1)
        await second.close()
        #expect(await eventually { await setup.host.entries.isEmpty })
        await setup.stop()
    }

    @Test func registersAgainWhenAMenuBarStarts() async throws {
        let setup = try await setUp(hosting: false)
        await setup.client.show()
        try await setup.host.start()
        #expect(await eventually { await setup.host.entries.map(\.item) == [Self.item] })
        await setup.stop()
    }
}
