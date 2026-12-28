//
//  StatusItemHost.swift
//  CacaoSDL
//
//  Created by Alsey Coleman Miller on 11/13/26.
//

import CacaoRender
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Cacao
import CacaoCompositor
import CacaoHost
import SDL3Swift

#if os(Linux)
internal import CacaoDBusMenu
internal import DBus
#endif

/// A menu bar extra. Where the Cacao desktop's menu bar hosts apps' own
/// status items, it's one of those: see `DesktopStatusItem`. Elsewhere it's
/// an SDL tray icon: the menu bar's status area on macOS, the system tray
/// on other desktops. The tray's menu holds the buttons of the extra's
/// content, from a graph of the content outside any window.
@MainActor
final class StatusItemHost {

    private let description: StatusItemDescription

    private let textEngine: SilicaTextEngine

    /// The tray icon, until the item closes.
    private var tray: SDLTray?

    #if os(Linux)
    /// The extra in the desktop's menu bar, instead of a tray icon.
    private var desktopItem: DesktopStatusItem?
    #endif

    private var isClosed = false

    private let graph: ViewGraph

    /// The items the menu shows, to rebuild it only when they change.
    private var shown: [String] = []

    /// Shows the extra: `index` tells an app's extras apart.
    init(description: StatusItemDescription, index: Int = 0, textEngine: SilicaTextEngine) {
        self.description = description
        self.textEngine = textEngine
        var environment = EnvironmentValues()
        environment.openURL = OpenURLAction { url in
            HostRuntime.open(url)
        }
        environment.openWindow = OpenWindowAction { id, value in
            SDLHost.windowRequests.append(.open(id: id, value: value))
        }
        environment.dismissWindow = DismissWindowAction { id in
            if let id { SDLHost.windowRequests.append(.closeScene(id)) }
        }
        self.graph = ViewGraph(rootView: description.content, environment: environment, textEngine: textEngine)
        #if os(Linux)
        Task {
            await showOnDesktop(index: index)
        }
        #else
        showInTray()
        #endif
    }

    #if os(Linux)
    /// Shows the extra in the desktop's menu bar, if one hosts apps' own
    /// status items, and in the tray otherwise.
    private func showOnDesktop(index: Int) async {
        guard let connection = try? await DBusConnection.connect(to: .session) else {
            showInTray()
            return
        }
        guard await MenuBarItemClient.isHostAvailable(on: connection) else {
            await connection.close()
            showInTray()
            return
        }
        let item = await DesktopStatusItem(description: description, content: graph, index: index,
                                           connection: connection, textEngine: textEngine)
        guard !isClosed else {
            item.close()
            return
        }
        desktopItem = item
    }
    #endif

    private func showInTray() {
        guard !isClosed else { return }
        let icon = Self.iconSurface(description, textEngine: textEngine)
        tray = try? SDLTray(icon: icon, tooltip: description.title)
        update()
    }

    /// Updates the content and rebuilds the menu if its items changed.
    func update() {
        #if os(Linux)
        if let desktopItem {
            desktopItem.update()
            return
        }
        #endif
        guard tray != nil else { return }
        graph.update()
        graph.layout(in: CGSize(width: 320, height: 2000))
        let items = graph.menuItems()
        let signature = items.map { "\($0.kind)|\($0.title)|\($0.isEnabled)" }
        guard signature != shown, let menu = try? tray?.menu() else { return }
        shown = signature
        menu.removeAll()
        for item in items {
            switch item.kind {
            case .separator:
                _ = try? menu.insert(nil)
            case .button:
                let action = item.action
                // SDL calls a tray entry's action on the main thread.
                _ = try? menu.insert(item.title, isEnabled: item.isEnabled) {
                    MainActor.assumeIsolated { action() }
                }
            }
        }
    }

    func close() {
        isClosed = true
        // The tray icon goes with its last reference.
        tray = nil
        #if os(Linux)
        desktopItem?.close()
        desktopItem = nil
        #endif
    }

    /// What the tray's icon is drawn in. Only macOS recolors it to match the
    /// bar. GNOME's top bar is dark in light mode too.
    private static var iconColor: Color {
        #if os(Linux)
        let desktop = ProcessInfo.processInfo.environment["XDG_CURRENT_DESKTOP"] ?? ""
        return desktop.contains("GNOME") || HostRuntime.systemAppearance == .dark ? .white : .black
        #else
        return .black
        #endif
    }

    /// The extra's symbol, or else its title, drawn for the tray.
    private static func iconSurface(_ description: StatusItemDescription, textEngine: SilicaTextEngine) -> SDLSurface? {
        let view: AnyView = description.systemImage.map { name in
            AnyView(Image(systemName: name).font(.system(size: 16)).foregroundStyle(iconColor))
        } ?? AnyView(Text(description.title).font(.system(size: 13)).foregroundStyle(iconColor).fixedSize())
        let graph = ViewGraph(rootView: view, textEngine: textEngine)
        graph.layout(in: CGSize(width: 200, height: 22))
        guard let item = graph.displayList().items.first(where: { if case .content = $0.value { true } else { false } }),
              case let .content(content) = item.value else {
            return nil
        }
        let scale: CGFloat = 2
        // Bytes in R, G, B, A order, as the rasterizer draws them.
        guard let image = Rasterizer.rasterize(content, size: item.frame.size, scale: scale, textEngine: textEngine),
              let surface = try? SDLSurface(format: .rgba32, size: (width: image.width, height: image.height)) else {
            return nil
        }
        let pitch = surface.pitch
        _ = try? surface.withUnsafeMutableBytes { pixels in
            image.data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                guard let base = bytes.baseAddress else { return }
                for row in 0..<image.height {
                    memcpy(pixels.advanced(by: row * pitch), base.advanced(by: row * image.bytesPerRow), image.width * 4)
                }
            }
        }
        return surface
    }
}
