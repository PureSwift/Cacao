//
//  HostRuntime.swift
//  CacaoHost
//
//  Created by Alsey Coleman Miller on 11/19/26.
//

import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import CacaoRender
import CacaoCompositor
import SDL3Swift

/// The SDL3 host: windows, the main loop and frame clock, and input.
///
/// A client opens windows, each showing a `HostScene`, and runs the loop.
/// The host knows nothing of what the scenes are made with.
@MainActor
public enum HostRuntime {

    /// The version of the SDL library loaded at run time, as `major.minor.micro`.
    public nonisolated static var sdlVersion: String {
        SDL.version.description
    }

    /// Seconds since SDL started, from its high resolution clock.
    public static var now: Double {
        Double(SDL.ticks) / 1_000_000_000
    }

    /// Whether the system shows light or dark windows: on Linux what the
    /// desktop's settings portal says, else what SDL reports, or what the
    /// desktop's settings say when SDL can't tell.
    public static var systemAppearance: HostAppearance {
        DesktopAppearance.current
    }

    /// The color the system tints controls with, if it says: on Linux the
    /// settings portal's accent color.
    public static var systemAccentColor: ResolvedColor? {
        DesktopAppearance.accentColor
    }

    /// Whether the system asks for higher contrast: on Linux the settings
    /// portal's contrast.
    public static var prefersIncreasedContrast: Bool {
        DesktopAppearance.prefersIncreasedContrast
    }

    /// The window buttons the system asks title bars drawn by apps to show,
    /// in the format of GNOME's `button-layout` setting, such as
    /// `close,minimize,maximize:`: on Linux what the settings portal says.
    /// `nil` when the system doesn't say.
    public static var windowButtonLayout: String? {
        DesktopAppearance.windowButtonLayout
    }

    /// Tells every window's scene the system's appearance changed.
    static func systemAppearanceChanged() {
        let appearance = systemAppearance
        let now = now
        windows.forEach { $0.scene?.handle(.appearanceChanged(appearance), time: now) }
    }

    // MARK: Options

    /// The SDL renderer windows draw with, such as `opengles2`, or `nil`
    /// for SDL's choice. Defaults to the `CACAO_RENDERER` environment
    /// variable.
    public static var rendererName: String? = ProcessInfo.processInfo.environment["CACAO_RENDERER"]

    /// The app's identifier, such as `com.example.Notes`: the Wayland
    /// `app_id` and X11 window class of the windows opened after it's set,
    /// which docks match to desktop entries. Defaults to the main bundle's
    /// identifier; with none, SDL uses the executable's name.
    public static var appIdentifier: String? = Bundle.main.bundleIdentifier

    /// The identifier SDL was last given.
    private static var appliedAppIdentifier: String?

    /// Gives SDL the app's identifier, for windows about to be made.
    static func applyAppIdentifier() {
        guard appIdentifier != appliedAppIdentifier else { return }
        do {
            try SDL.setAppMetadataProperty("SDL.app.metadata.identifier", appIdentifier)
            appliedAppIdentifier = appIdentifier
        } catch {
            print("Cacao: the app identifier wasn't set: \(error)")
        }
    }

    // MARK: Video

    /// Initializes SDL's video subsystem, runs `body`, then shuts SDL down.
    public static func withVideo<T>(_ body: () throws -> T) throws -> T {
        // SDL keeps the screen from blanking and locking while an app
        // runs, as a game wants. Apps aren't games: the system's idle time
        // is left alone.
        _ = SDL.setHint("SDL_VIDEO_ALLOW_SCREENSAVER", "1")
        do {
            try SDL.initialize(subSystems: [.video])
        } catch {
            throw HostError(message: error.errorMessage)
        }
        defer { SDL.quit() }
        return try body()
    }

    /// The text engine windows measure and draw with, while the host runs.
    package private(set) static var textEngine: SilicaTextEngine?

    // MARK: Windows

    /// The open windows.
    public private(set) static var windows: [HostWindow] = []

    /// The window with keyboard focus.
    public static var keyWindow: HostWindow? {
        windows.first(where: \.isKey)
    }

    /// The screens a window can be put in a layer of, in the order they
    /// came, as of the last time the loop woke. Empty where the system has
    /// no layers, and a window for a layer opens as a window.
    public static var layerScreens: [HostScreenID] {
        #if os(Linux)
        return WaylandLayerShell.screens
        #else
        return []
        #endif
    }

    /// Whether a window in the session lock layer locks the session:
    /// false where the system has no such lock, and the window opens as a
    /// window, locking nothing.
    public static var canLockSession: Bool {
        #if os(Linux)
        return WaylandSessionLock.current != nil
        #else
        return false
        #endif
    }

    /// Whether the session is locked, with this app its lock screen, as of
    /// the last time the loop woke. The system answers a little after the
    /// first lock window opens.
    public static var isSessionLocked: Bool {
        #if os(Linux)
        return WaylandSessionLock.isLocked
        #else
        return false
        #endif
    }

    /// Unlocks the session this app's windows in the session lock layer
    /// locked, and closes them. Nothing else unlocks it: not closing the
    /// windows, nor the app exiting.
    public static func unlockSession() {
        #if os(Linux)
        WaylandSessionLock.unlock()
        #endif
        for window in windows where window.isSessionLock {
            close(window)
        }
    }

    /// Opens a window showing the scene `makeScene` returns for it: among
    /// the other windows, or in a layer of the screen if `layer` is given
    /// and the system has layers. With `decorations` of `.none`, the
    /// window has no title bar or borders of its own: the scene draws
    /// them, and says where the window moves from.
    @discardableResult
    public static func openWindow(
        title: String,
        size: CGSize,
        layer: HostLayerSurface? = nil,
        decorations: HostWindowDecorations = .system,
        makeScene: (HostWindow) -> any HostScene
    ) -> HostWindow? {
        guard let textEngine,
              let window = HostWindow(title: title, size: size, textEngine: textEngine, layer: layer, decorations: decorations) else {
            return nil
        }
        window.scene = makeScene(window)
        windows.append(window)
        return window
    }

    /// Draws a scene in a window that never shows, and saves the drawing
    /// as a PNG. Returns whether it was saved.
    public static func snapshot(
        size: CGSize,
        to path: String,
        makeScene: (HostWindow) -> any HostScene
    ) -> Bool {
        guard let textEngine,
              let window = HostWindow(title: "", size: size, textEngine: textEngine, isHidden: true) else {
            return false
        }
        window.scene = makeScene(window)
        defer { window.close() }
        return window.snapshot(to: path, now: now)
    }

    /// Closes a window or a popup, and the popups that belong to it.
    public static func close(_ window: HostWindow) {
        // A popup's own popups go first.
        for popup in popups.reversed() where popup.parentWindow === window {
            close(popup)
        }
        if let index = windows.firstIndex(where: { $0 === window }) {
            windows.remove(at: index)
        } else if let index = popups.firstIndex(where: { $0 === window }) {
            popups.remove(at: index)
        } else {
            return
        }
        window.close()
    }

    // MARK: Popups

    /// The open popups, each after the window or popup it belongs to.
    public private(set) static var popups: [HostWindow] = []

    /// Opens a popup of a window or of another popup, showing the scene
    /// `makeScene` returns for it, as a surface of its own that can extend
    /// past the window's edges. Returns nil where it can't be one
    /// (`opensPopupWindows` is false, or the system refused): then draw
    /// the popup inside the window instead.
    @discardableResult
    public static func openPopup(
        of parent: HostWindow,
        placement: HostPopupPlacement,
        makeScene: (HostWindow) -> any HostScene
    ) -> HostWindow? {
        guard opensPopupWindows, let textEngine,
              windows.contains(where: { $0 === parent }) || popups.contains(where: { $0 === parent }),
              let popup = HostWindow(popupOf: parent, placement: placement, textEngine: textEngine) else {
            return nil
        }
        popup.scene = makeScene(popup)
        popups.append(popup)
        return popup
    }

    /// Dismisses SDL's popup menus once none of the app's windows has the
    /// keyboard, as after a click in another app; on Wayland the
    /// compositor does.
    private static func dismissPopupsWithoutFocus() {
        guard !popups.isEmpty, SDL.currentVideoDriver != "wayland" else { return }
        guard !windows.contains(where: \.isKey) else { return }
        for popup in popups where popup.parentWindow?.isPopup == false {
            popup.onPopupDismissed?()
        }
    }

    // MARK: Loop

    /// Whether the loop keeps running with no windows open, as for an app
    /// that lives in the menu bar.
    public static var runsWithoutWindows: @MainActor () -> Bool = { false }

    private static var wakeHooks: [@MainActor () -> Void] = []

    /// Adds work to run each time the loop wakes, after events and before
    /// frames: where clients pump their own queues and run loops.
    public static func addWakeHook(_ hook: @escaping @MainActor () -> Void) {
        wakeHooks.append(hook)
    }

    nonisolated(unsafe) private static var wakeEvent: UInt32 = 0

    /// The longest the loop sleeps while idle, in seconds: what it can't be
    /// woken for, such as a client's own connection it polls in a wake
    /// hook, waits at most this long. Where work for the main actor can't
    /// wake the loop, it's a frame.
    #if os(Linux)
    public static var longestWait = 0.25
    #else
    public static var longestWait = 1.0 / 60
    #endif

    #if os(Linux)
    /// Wakes the loop for work SDL doesn't see.
    private static var wakeMonitor: HostWakeMonitor?

    /// File descriptors clients asked to be woken for, kept for a monitor
    /// that starts later.
    private static var wakeSources: [Int32] = []
    #endif

    /// Wakes the loop when a file descriptor can be read, as for a
    /// connection a wake hook reads, instead of after `longestWait`.
    /// Returns false where the system can't.
    @discardableResult
    public static func addWakeSource(fileDescriptor: Int32) -> Bool {
        #if os(Linux)
        guard !wakeSources.contains(fileDescriptor) else { return true }
        wakeSources.append(fileDescriptor)
        wakeMonitor?.add(fileDescriptor)
        return true
        #else
        return false
        #endif
    }

    /// How long to wait, in milliseconds, from `now` until a time, at most
    /// `longestWait`: rounded up, so the loop doesn't wake just before.
    nonisolated static func waitTimeout(until deadline: Double?, now: Double, longest: Double) -> Int32 {
        let wait = min(max((deadline ?? .infinity) - now, 0), longest)
        return Int32((wait * 1000).rounded(.up))
    }

    /// Wakes the loop from any thread, so wake hooks run without waiting
    /// for input.
    public nonisolated static func wake() {
        guard wakeEvent != 0 else { return }
        SDL.pushUserEvent(type: wakeEvent)
    }

    /// Runs an app's entry point as the platform needs it run. On iOS the
    /// system's app launch comes first, which SDL does, calling `body` once
    /// the app is up; everywhere else `body` just runs.
    public static func runApp(_ body: @escaping @MainActor () -> Void) {
        #if os(iOS) || os(tvOS) || os(visionOS)
        appMain = body
        _ = SDL_RunApp(CommandLine.argc, CommandLine.unsafeArgv, { _, _ in
            MainActor.assumeIsolated {
                HostRuntime.appMain?()
            }
            return 0
        }, nil)
        #else
        body()
        #endif
    }

    #if os(iOS) || os(tvOS) || os(visionOS)
    /// The app's entry point, for SDL to call after launch.
    private static var appMain: (@MainActor () -> Void)?
    #endif

    /// Starts SDL, runs `setup` (which opens the first windows), then runs
    /// the loop until the last window closes.
    public static func run(_ setup: () -> Void) {
        // Deliver macOS's own trackpad momentum as wheel events.
        _ = SDL.setHint("SDL_MAC_SCROLL_MOMENTUM", "1")
        do {
            try withVideo {
                // Asked while the app sets up, for the first window.
                DesktopAppearance.start()
                textEngine = SilicaTextEngine()
                wakeEvent = SDL.registerEvents() ?? 0
                #if os(Linux)
                if wakeEvent != 0 {
                    wakeMonitor = HostWakeMonitor { HostRuntime.wake() }
                    wakeSources.forEach { wakeMonitor?.add($0) }
                }
                #endif
                defer {
                    #if os(Linux)
                    wakeMonitor?.stop()
                    wakeMonitor = nil
                    wakeSources = []
                    #endif
                    wakeEvent = 0
                    wakeHooks = []
                    textEngine = nil
                    appliedAppIdentifier = nil
                }
                #if os(Linux)
                // Bound when a window first asks, and let go of after the
                // windows close.
                defer {
                    WaylandPopups.stop()
                    WaylandLayerShell.stop()
                    WaylandSessionLock.stop()
                    WaylandAppMenu.stop()
                    WaylandStatusItems.stop()
                }
                #endif
                setup()
                guard !windows.isEmpty || runsWithoutWindows() else {
                    print("Cacao: no windows to show: \(SDLError.current()?.errorMessage ?? "none were opened")")
                    return
                }
                #if os(Linux)
                WaylandGestures.start()
                WaylandPopups.start()
                defer { WaylandGestures.stop() }
                #endif
                runLoop()
                for popup in popups.reversed() {
                    close(popup)
                }
                let remaining = windows
                windows = []
                remaining.forEach { $0.close() }
            }
        } catch {
            print("Cacao: \(error)")
        }
    }

    /// Whether the app asked to quit, which ends the loop when it next
    /// goes around.
    private static var quitRequested = false

    /// Quits the app: the loop ends, and the windows close.
    public static func quit() {
        quitRequested = true
        wake()
    }

    /// Waits for events while idle, and runs a frame per display refresh
    /// while anything animates; frames wait for vsync when presented.
    private static func runLoop() {
        quitRequested = false
        defer { quitRequested = false }
        // When the main run loop's next timer fires.
        var timerDeadline: Double?
        while (!windows.isEmpty || runsWithoutWindows()) && !quitRequested {
            let animating = windows.contains(where: \.isAnimating) || popups.contains(where: \.isAnimating)
            var next: SDLEvent?
            if animating {
                next = SDL.pollEvent()
            } else {
                // Idle: sleep until an event, work for the main actor, a
                // timer, or what a window waits for, as a clock's tick.
                let deadline = (windows + popups).compactMap(\.nextUpdateTime).min().map { min($0, timerDeadline ?? $0) } ?? timerDeadline
                next = SDL.waitEvent(timeout: waitTimeout(until: deadline, now: now, longest: longestWait))
            }
            // Everything that runs now, not only input, is at this time.
            let woke = now
            for window in windows + popups {
                window.scene?.advanceClock(to: woke)
            }
            while let event = next {
                if !handle(event) {
                    return
                }
                next = SDL.pollEvent()
            }
            #if os(Linux)
            WaylandGestures.dispatch()
            WaylandLayerShell.dispatch()
            WaylandSessionLock.dispatch()
            WaylandPopups.dispatch()
            // Windows in a layer the compositor took away, and a lock
            // screen's when the lock was refused.
            for window in windows where window.isLayerClosed {
                close(window)
            }
            #endif
            dismissPopupsWithoutFocus()
            timerDeadline = drainMainQueue()
            for hook in wakeHooks {
                hook()
            }
            let now = now
            // Popups after their windows, whose scenes update first.
            for window in windows + popups {
                window.frame(now: now)
            }
            if windows.contains(where: \.didSaveScreenshot) {
                return
            }
        }
    }

    /// Returns false to quit.
    private static func handle(_ event: SDLEvent) -> Bool {
        let now = now
        switch event {
        case .quit:
            return false
        case let .window(windowID, .closeRequested):
            if let window = windows.first(where: { $0.id == windowID }) {
                close(window)
            } else if let popup = popups.first(where: { $0.id == windowID }) {
                popup.onPopupDismissed?()
            }
            return !windows.isEmpty || runsWithoutWindows()
        case .systemThemeChanged:
            systemAppearanceChanged()
        case .user:
            // A wake: the loop goes around, running its hooks.
            break
        default:
            if let windowID = event.windowID,
               let window = windows.first(where: { $0.id == windowID }) ?? popups.first(where: { $0.id == windowID }) {
                window.handle(event, now: now)
            }
        }
        return true
    }

    /// Runs work scheduled on the main actor, such as tasks and timers.
    /// Returns when the next timer fires, on the host's clock.
    private static func drainMainQueue() -> Double? {
        guard let date = RunLoop.main.limitDate(forMode: .default), date != .distantFuture else {
            return nil
        }
        return now + date.timeIntervalSinceNow
    }

    // MARK: Clipboard

    /// The text on the system's clipboard.
    public static var clipboardText: String? {
        get {
            SDL.hasClipboardText ? SDL.clipboardText : nil
        }
        set {
            SDL.clipboardText = newValue ?? ""
        }
    }

    /// Opens a URL with the system's handler for it.
    public static func open(_ url: URL) {
        try? SDL.open(url: url.absoluteString)
    }
}

/// An error starting SDL.
public struct HostError: Error, CustomStringConvertible {

    public let message: String

    public var description: String {
        "SDL: \(message)"
    }
}

#if os(iOS) || os(tvOS) || os(visionOS)
/// `SDL_RunApp`, from SDL's main header, which SDL's own header doesn't
/// include.
@_silgen_name("SDL_RunApp")
private func SDL_RunApp(
    _ argc: Int32,
    _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?,
    _ mainFunction: @convention(c) (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32,
    _ reserved: UnsafeMutableRawPointer?
) -> Int32
#endif
