//
//  CacaoSDL.swift
//  CacaoSDL
//
//  Created by Alsey Coleman Miller on 11/13/26.
//

import CacaoRender
@_exported import Cacao
import CacaoHost
import CacaoCompositor
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

extension App {

    /// Runs the app: opens a window for each of its scenes and runs the
    /// main loop until the last window closes.
    @MainActor
    public static func main() {
        HostRuntime.runApp {
            SDLHost.run(Self())
        }
    }
}

/// Runs SwiftUI apps on the SDL3 host: a window for each scene, each
/// showing a view graph.
@MainActor
public enum SDLHost {

    /// The version of the SDL library loaded at run time, as `major.minor.micro`.
    public nonisolated static var sdlVersion: String {
        HostRuntime.sdlVersion
    }

    /// The app's identifier, such as `com.example.Notes`: the Wayland
    /// `app_id` and X11 window class of its windows, which docks match to
    /// desktop entries. Defaults to the main bundle's identifier; with
    /// none, the executable's name is used. Set it in the app's `init()`
    /// to name the first window too.
    public static var appIdentifier: String? {
        get { HostRuntime.appIdentifier }
        set { HostRuntime.appIdentifier = newValue }
    }

    /// Whether the app's menus are served to the desktop's global menu bar
    /// on Linux, over `com.canonical.dbusmenu`. Set it to `false` in the
    /// app's `init()` for an app that shows no menus, such as a panel.
    /// Apps whose windows are all in layers of the screen serve none.
    public static var exportsMenus = true

    /// Whether windows in the session lock layer lock the session: false
    /// where the system has no such lock, and they open as windows.
    public static var canLockSession: Bool {
        HostRuntime.canLockSession
    }

    /// Whether the session is locked, with this app its lock screen. The
    /// system answers a little after the first lock window opens.
    public static var isSessionLocked: Bool {
        HostRuntime.isSessionLocked
    }

    /// Unlocks the session the app's windows in the session lock layer
    /// locked, and closes them, once whoever is there has shown who they
    /// are. Nothing else unlocks it.
    public static func unlockSession() {
        screenWindows.removeAll { $0.description.layer?.layer == .sessionLock }
        HostRuntime.unlockSession()
    }

    /// Whether a menu bar outside the app's windows shows the app's menus:
    /// the system's on macOS, and on Linux a global menu bar, where the
    /// compositor ties windows to their menus or a menu bar owns
    /// `com.canonical.AppMenu.Registrar` on the session bus. Known once the
    /// app runs, and it can change while it does.
    public static var menusShownByDesktop: Bool {
        #if os(macOS)
        true
        #elseif os(Linux)
        DBusMainMenu.isShownByDesktop
        #else
        false
        #endif
    }

    /// Initializes SDL's video subsystem, runs `body`, then shuts SDL down.
    public static func withVideo<T>(_ body: () throws -> T) throws -> T {
        try HostRuntime.withVideo(body)
    }

    /// Runs an app until its windows close.
    public static func run<A: App>(_ app: A) {
        HostRuntime.run {
            guard let textEngine = HostRuntime.textEngine else { return }
            // In a debug build, previews are drawn to the build folder.
            PreviewSnapshots.generate(textEngine: textEngine)
            // The first scene's window opens at launch; the others open
            // with `openWindow`.
            descriptions = app.body.windowDescriptions()
            statusItems = app.body.statusItemDescriptions().enumerated().map { index, description in
                StatusItemHost(description: description, index: index, textEngine: textEngine)
            }
            for description in descriptions.filter(\.opensAtLaunch).prefix(1) {
                open(description)
            }
            HostRuntime.runsWithoutWindows = { !statusItems.isEmpty }
            HostRuntime.addWakeHook {
                handleWindowRequests()
                followScreens()
                for item in statusItems {
                    item.update()
                }
            }
            #if os(macOS)
            let launchGraph = scenes.first?.graph
            MainMenu.install {
                (HostRuntime.keyWindow?.scene as? WindowScene)?.graph ?? scenes.first?.graph ?? launchGraph
            }
            #elseif os(Linux)
            // Apps with only panels and docks have no menus to serve.
            if exportsMenus, descriptions.contains(where: { $0.layer == nil }) {
                DBusMainMenu.install()
            }
            #endif
        }
        #if os(Linux)
        DBusMainMenu.stop()
        #endif
        statusItems.forEach { $0.close() }
        statusItems = []
        descriptions = []
        windowRequests = []
        screenWindows = []
    }

    /// The SwiftUI scenes of the open windows.
    private static var scenes: [WindowScene] {
        HostRuntime.windows.compactMap { $0.scene as? WindowScene }
    }

    /// Opens a scene's window, or one on every screen for a scene whose
    /// windows are in a layer of each: those are kept up with the screens
    /// from then on. Returns the window, or the first of them.
    @discardableResult
    private static func open(_ description: WindowDescription, value: AnyHashable? = nil) -> HostWindow? {
        let screens = HostRuntime.layerScreens
        guard description.layer?.screens == .all, !screens.isEmpty else {
            return open(description, value: value, screen: nil)
        }
        var group = ScreenWindows(description: description, value: value)
        for screen in screens {
            group.windows[screen] = open(description, value: value, screen: screen)
        }
        group.screens = Set(screens)
        screenWindows.append(group)
        return screens.first.flatMap { group.windows[$0] }
    }

    /// A scene's windows in a layer of every screen.
    private struct ScreenWindows {

        let description: WindowDescription

        let value: AnyHashable?

        var windows: [HostScreenID: HostWindow] = [:]

        /// The screens a window was opened on. A screen that comes back
        /// is a new one, so each is tried once.
        var screens: Set<HostScreenID> = []
    }

    private static var screenWindows: [ScreenWindows] = []

    /// Opens a window on each screen that came, for the scenes with one on
    /// every screen. The system closes the window of a screen that went.
    private static func followScreens() {
        guard !screenWindows.isEmpty else { return }
        let screens = HostRuntime.layerScreens
        let open = Set(HostRuntime.windows.map(ObjectIdentifier.init))
        for index in screenWindows.indices {
            var group = screenWindows[index]
            // Windows the system closed with their screens.
            group.windows = group.windows.filter { open.contains(ObjectIdentifier($0.value)) }
            for screen in screens where !group.screens.contains(screen) {
                group.screens.insert(screen)
                group.windows[screen] = Self.open(group.description, value: group.value, screen: screen)
            }
            group.screens.formIntersection(screens)
            screenWindows[index] = group
        }
    }

    /// Closes a window the app asked to close. One of a scene's windows on
    /// every screen closes them all, and no more open for new screens.
    private static func close(_ window: HostWindow) {
        guard let index = screenWindows.firstIndex(where: { group in group.windows.values.contains { $0 === window } }) else {
            HostRuntime.close(window)
            return
        }
        let group = screenWindows.remove(at: index)
        for window in group.windows.values {
            HostRuntime.close(window)
        }
    }

    private static func open(_ description: WindowDescription, value: AnyHashable?, screen: HostScreenID?) -> HostWindow? {
        guard let textEngine = HostRuntime.textEngine else { return nil }
        var layer = description.layer.map(HostLayerSurface.init)
        layer?.screen = screen
        return HostRuntime.openWindow(
            title: description.title,
            size: description.defaultSize ?? CGSize(width: 800, height: 600),
            layer: layer,
            decorations: description.windowStyle.chrome(for: InterfaceLook.appDefault).drawsOwnDecorations ? .none : .system
        ) { window in
            WindowScene(description: description, value: value, window: window, textEngine: textEngine)
        }
    }

    /// A request from views to open or close windows.
    enum WindowRequest {
        case open(id: String?, value: AnyHashable?)
        case close(HostWindow)
        case closeScene(String)
    }

    /// Requests from `openWindow` and `dismissWindow`, handled each time
    /// the loop wakes.
    static var windowRequests: [WindowRequest] = [] {
            // Asked for from anywhere, as a tray menu's action: the loop goes
            // around to open or close the window.
            didSet {
                if !windowRequests.isEmpty {
                    HostRuntime.wake()
                }
            }
    }

    /// The app's scenes' windows.
    private static var descriptions: [WindowDescription] = []

    /// The app's menu bar extras.
    private static var statusItems: [StatusItemHost] = []

    private static func handleWindowRequests() {
        let requests = windowRequests
        windowRequests.removeAll()
        for request in requests {
            switch request {
            case let .open(id, value):
                let description = descriptions.first { candidate in
                    if let id { return candidate.id == id }
                    return value != nil && candidate.makeRootView != nil
                }
                guard let description else { continue }
                // A unique window shows again instead of opening twice.
                if description.isUnique,
                   let existing = scenes.first(where: { $0.sceneID == description.id && $0.sceneID != nil }) {
                    existing.window?.raise()
                    continue
                }
                open(description, value: value)
            case let .close(window):
                close(window)
            case let .closeScene(sceneID):
                for scene in scenes where scene.sceneID == sceneID {
                    if let window = scene.window {
                        close(window)
                    }
                }
            }
        }
    }
}

/// An error starting SDL.
public typealias SDLHostError = HostError

extension HostLayerSurface {

    /// The host's placement for a scene's: leading and trailing are the
    /// screen's left and right.
    init(_ placement: WindowLayerPlacement) {
        var edges: Edges = []
        if placement.edges.contains(.top) { edges.insert(.top) }
        if placement.edges.contains(.bottom) { edges.insert(.bottom) }
        if placement.edges.contains(.leading) { edges.insert(.left) }
        if placement.edges.contains(.trailing) { edges.insert(.right) }
        let layer: Layer = switch placement.layer {
        case .background: .background
        case .bottom: .bottom
        case .top: .top
        case .overlay: .overlay
        case .sessionLock: .sessionLock
        }
        let keyboard: KeyboardInteractivity = switch placement.keyboardInteractivity {
        case .none: .none
        case .exclusive: .exclusive
        case .onDemand: .onDemand
        }
        self.init(
            layer: layer,
            edges: edges,
            exclusiveZone: placement.exclusiveZone,
            margins: HostInsets(
                top: placement.margins.top,
                left: placement.margins.leading,
                bottom: placement.margins.bottom,
                right: placement.margins.trailing
            ),
            keyboardInteractivity: keyboard,
            namespace: placement.namespace,
            isOpaque: placement.isOpaque
        )
    }
}
