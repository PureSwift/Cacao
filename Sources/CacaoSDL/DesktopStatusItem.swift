//
//  DesktopStatusItem.swift
//  CacaoSDL
//

#if os(Linux)
import CacaoRender
import Foundation
import Cacao
import CacaoCompositor
internal import CacaoDBusMenu
import CacaoHost
internal import DBus

/// A menu bar extra in the Cacao desktop's menu bar, over the desktop's own
/// interface for status items: the app draws the extra's label itself, as
/// wide as it is, and the menu bar shows the drawing. A click opens the
/// menu of the content's buttons, in the bar, or the content in a window
/// the desktop places under the extra.
@MainActor
final class DesktopStatusItem {

    private let description: StatusItemDescription

    private let textEngine: SilicaTextEngine

    /// The content, outside any window, to read the menu's items from.
    private let content: ViewGraph

    /// The label, to draw.
    private let label: ViewGraph

    private let connection: DBusConnection

    private let client: MenuBarItemClient

    /// Serves the menu, for an extra that shows one.
    private let exporter: DBusMenuExporter?

    /// What each of the menu's items does.
    private var actions: [Int32: @MainActor () -> Void] = [:]

    /// The menu's items as last served, to serve them only when they change.
    private var servedMenu: [String]?

    /// The label as last drawn, to draw it only when it changes.
    private var drawnLabel: DisplayList?

    /// The content's window, while it's open.
    private weak var window: HostWindow?

    /// When a press outside the content's window last closed it.
    private var dismissed: Date?

    /// The label's pixels per point: enough for any screen.
    private static let scale: CGFloat = 2

    /// How tall a label can be: the menu bar's height.
    private static let barHeight: CGFloat = 28

    /// Shows an extra in the menu bar, on a connection to the session bus
    /// where a menu bar hosts such items. Each extra has a path of its own
    /// under `index`.
    init(description: StatusItemDescription, content: ViewGraph, index: Int, connection: DBusConnection, textEngine: SilicaTextEngine) async {
        self.description = description
        self.content = content
        self.connection = connection
        self.textEngine = textEngine
        var environment = EnvironmentValues()
        environment.colorScheme = HostRuntime.systemAppearance == .dark ? .dark : .light
        self.label = ViewGraph(rootView: Self.labelView(description), environment: environment, textEngine: textEngine)
        let path = DBusObjectPath(rawValue: MenuBarItemInterface.defaultItemPath.rawValue + "/\(index)")!
        let menuPath = DBusObjectPath(rawValue: path.rawValue + "/Menu")!
        let showsMenu = description.style == MenuBarExtraStyleKind(.menu)
        let box = Box()
        if showsMenu {
            let exporter = DBusMenuExporter(connection: connection, path: menuPath) { event in
                guard event.kind == .clicked else { return }
                await box.item?.perform(event.id)
            } onAboutToShow: { _ in
                await box.item?.serveMenu()
            }
            await exporter.export()
            self.exporter = exporter
        } else {
            self.exporter = nil
        }
        let item = MenuBarItem(
            identifier: HostRuntime.appIdentifier ?? description.title,
            toolTip: description.title,
            menu: showsMenu ? menuPath : nil,
            opensMenu: showsMenu
        )
        self.client = MenuBarItemClient(connection: connection, path: path, item: item) { click in
            await box.item?.clicked(click)
        }
        box.item = self
        await serveMenu()
        await client.update(drawnItem(item))
        await client.show()
    }

    /// Lets the bus's handlers reach the extra, which they're made before.
    @MainActor
    private final class Box {
        weak var item: DesktopStatusItem?
    }

    // MARK: Updating

    /// Shows the label and the menu as they are now, if they changed.
    func update() {
        label.update()
        label.layout(in: CGSize(width: 2000, height: Self.barHeight))
        let labelChanged = label.displayList() != drawnLabel
        content.update()
        if window == nil {
            content.layout(in: CGSize(width: 320, height: 2000))
        }
        let menuChanged = exporter != nil && menuSignature() != servedMenu
        guard labelChanged || menuChanged else { return }
        Task {
            if menuChanged { await serveMenu() }
            if labelChanged { await client.update(drawnItem(await client.item)) }
        }
    }

    /// Takes the extra off the bar.
    func close() {
        if let window { HostRuntime.close(window) }
        let client = client
        let exporter = exporter
        Task.detached {
            await client.remove()
            await exporter?.unexport()
        }
    }

    // MARK: The label

    /// The extra's own label, or its symbol, or else its title.
    private static func labelView(_ description: StatusItemDescription) -> AnyView {
        if let label = description.label {
            return AnyView(label.font(.system(size: 13)).fixedSize())
        }
        if let name = description.systemImage {
            return AnyView(Image(systemName: name).font(.system(size: 15)).foregroundStyle(Color.black))
        }
        return AnyView(Text(description.title).font(.system(size: 13)).foregroundStyle(Color.black).fixedSize())
    }

    /// The item with the label as it's drawn now. A symbol or a title is a
    /// template, which the bar draws in its own text color; a label of the
    /// extra's own is shown as it's drawn.
    private func drawnItem(_ item: MenuBarItem) -> MenuBarItem {
        var item = item
        let list = label.displayList()
        drawnLabel = list
        item.image = Self.draw(list, textEngine: textEngine).map { png in
            MenuBarItem.Image(png: [UInt8](png), scale: Double(Self.scale), isTemplate: description.label == nil)
        }
        // Without a drawing, the bar shows the title.
        item.title = item.image == nil ? description.title : ""
        return item
    }

    /// A PNG of a display list's content: its text, symbols, images and
    /// shapes, each drawn where it is. Nothing clips or fades them.
    private static func draw(_ list: DisplayList, textEngine: SilicaTextEngine) -> Data? {
        let contents: [(frame: CGRect, content: DisplayList.Content)] = list.items.compactMap { item in
            guard case let .content(content) = item.value, item.frame.width > 0, item.frame.height > 0 else { return nil }
            return (item.frame, content)
        }
        guard let first = contents.first else { return nil }
        let bounds = contents.dropFirst().reduce(first.frame) { $0.union($1.frame) }.integral
        let width = Int(bounds.width * scale)
        let height = Int(bounds.height * scale)
        guard width > 0, height > 0, width <= 4096, height <= 512 else { return nil }
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        for (frame, content) in contents {
            guard let image = Rasterizer.rasterize(content, size: frame.size, scale: scale, textEngine: textEngine) else { continue }
            let originX = Int(((frame.minX - bounds.minX) * scale).rounded())
            let originY = Int(((frame.minY - bounds.minY) * scale).rounded())
            image.data.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
                for row in 0 ..< image.height where originY + row >= 0 && originY + row < height {
                    for column in 0 ..< image.width where originX + column >= 0 && originX + column < width {
                        let from = row * image.bytesPerRow + column * 4
                        let to = (originY + row) * bytesPerRow + (originX + column) * 4
                        // Premultiplied, one over the other.
                        let alpha = UInt32(source[from + 3])
                        guard alpha > 0 else { continue }
                        for channel in 0 ..< 4 {
                            let over = UInt32(source[from + channel])
                            let under = UInt32(pixels[to + channel])
                            pixels[to + channel] = UInt8(min(255, over + under * (255 - alpha) / 255))
                        }
                    }
                }
            }
        }
        return Rasterizer.encodePNG(width: width, height: height, bytesPerRow: bytesPerRow, pixels: Data(pixels))
    }

    // MARK: The menu

    private func menuSignature() -> [String] {
        content.menuItems().map { "\($0.kind)|\($0.title)|\($0.isEnabled)" }
    }

    /// Serves the menu of the content's buttons, as they are now.
    private func serveMenu() async {
        guard let exporter else { return }
        content.update()
        content.layout(in: CGSize(width: 320, height: 2000))
        var actions: [Int32: @MainActor () -> Void] = [:]
        var children: [DBusMenuItem] = []
        for (index, item) in content.menuItems().enumerated() {
            let id = Int32(index + 1)
            switch item.kind {
            case .separator:
                children.append(.separator(id: id))
            case .button:
                actions[id] = item.action
                children.append(DBusMenuItem(id: id, title: item.title, isEnabled: item.isEnabled))
            }
        }
        self.actions = actions
        servedMenu = menuSignature()
        await exporter.update(.root(children))
    }

    /// Runs one of the menu's items.
    private func perform(_ id: Int32) {
        actions[id]?()
        HostRuntime.wake()
    }

    // MARK: The window

    /// A click that didn't open a menu: opens the content's window under
    /// the extra, or closes it.
    private func clicked(_ click: MenuBarItemClick) {
        guard description.style == MenuBarExtraStyleKind(.window) else { return }
        if let window {
            HostRuntime.close(window)
            self.window = nil
            HostRuntime.wake()
            return
        }
        // The press of a click on the extra closes its open window, as a
        // press anywhere outside it does: the click that follows doesn't
        // open it again.
        if let dismissed, Date().timeIntervalSince(dismissed) < 0.5 {
            self.dismissed = nil
            return
        }
        let frame = CGRect(x: CGFloat(click.frame.x), y: CGFloat(click.frame.y),
                           width: CGFloat(click.frame.width), height: CGFloat(click.frame.height))
        let scene = description.window
        let opened = HostRuntime.openWindow(title: description.title, size: windowSize(), decorations: .none) { window in
            WindowScene(description: scene, window: window, textEngine: textEngine)
        }
        opened?.anchor(underStatusItem: frame) { [weak self, weak opened] in
            // A click somewhere else closes it, as a menu closes.
            guard let self, let opened, self.window === opened else { return }
            HostRuntime.close(opened)
            self.window = nil
            self.dismissed = Date()
            HostRuntime.wake()
        }
        window = opened
        HostRuntime.wake()
    }

    /// The size the scene set, or else the content's own.
    private func windowSize() -> CGSize {
        if let size = description.windowSize { return size }
        content.update()
        content.layout(in: CGSize(width: 320, height: 2000))
        let bounds = content.contentFrame
        guard bounds.width > 0, bounds.height > 0 else { return CGSize(width: 320, height: 240) }
        return CGSize(width: max(160, min(640, bounds.width.rounded(.up))), height: max(60, min(800, bounds.height.rounded(.up))))
    }
}
#endif
