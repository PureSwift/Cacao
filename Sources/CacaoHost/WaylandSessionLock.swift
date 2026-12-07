//
//  WaylandSessionLock.swift
//  CacaoHost
//
//  Created by Alsey Coleman Miller on 12/7/26.
//

#if os(Linux)
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import CacaoRender
import SDL3Swift
internal import CacaoWayland

/// The compositor's lock on the session, for a lock screen's windows:
/// bound on SDL's Wayland connection when first asked about, and asked for
/// when the first of the windows opens.
@MainActor
enum WaylandSessionLock {

    private static var lock: OpaquePointer?

    /// Whether the compositor was asked, so a missing lock is asked once.
    private static var didBind = false

    /// The lock, if SDL uses Wayland and the compositor locks sessions.
    static var current: OpaquePointer? {
        if !didBind {
            didBind = true
            if SDL.currentVideoDriver == "wayland",
               let display = SDL.globalProperties.pointer("SDL.video.wayland.wl_display") {
                lock = cacao_wayland_session_lock_create(display)
                if lock == nil {
                    print("Cacao: the compositor has no session lock, so a lock screen's windows open as windows")
                }
            }
        }
        return lock
    }

    /// Whether the session is locked, by this app.
    static var isLocked: Bool {
        cacao_wayland_session_lock_state(lock) == CacaoSessionLockStateLocked
    }

    /// Whether the compositor refused the lock, or took it away.
    static var isFinished: Bool {
        cacao_wayland_session_lock_state(lock) == CacaoSessionLockStateFinished
    }

    /// Takes the compositor's answer, and delivers the configure events
    /// SDL read from the connection.
    static func dispatch() {
        cacao_wayland_session_lock_dispatch(lock)
    }

    /// Unlocks the session, before the lock's windows close.
    static func unlock() {
        cacao_wayland_session_lock_unlock(lock)
    }

    /// After the windows are closed. A session still locked stays locked.
    static func stop() {
        cacao_wayland_session_lock_destroy(lock)
        lock = nil
        didBind = false
    }

    /// Makes an SDL window whose Wayland surface is a lock screen's on a
    /// screen, the size of the screen, asking for the lock first if it
    /// hasn't been. Returns nil where sessions aren't locked, or when the
    /// compositor refused.
    static func makeWindow(title: String, size: CGSize, screen: HostScreenID?) -> (window: SDLWindow, surface: WaylandLockSurface)? {
        guard let lock = current else { return nil }
        // A lock that was refused is let go of, to ask again.
        if isFinished {
            cacao_wayland_session_lock_unlock(lock)
        }
        cacao_wayland_session_lock_lock(lock)
        let window: SDLWindow
        do {
            window = try SDLWindow { properties throws(SDLError) in
                try properties.setString("SDL.window.create.title", title)
                try properties.setNumber("SDL.window.create.width", Int64(max(size.width, 1)))
                try properties.setNumber("SDL.window.create.height", Int64(max(size.height, 1)))
                try properties.setBoolean("SDL.window.create.high_pixel_density", true)
                // A surface with no role, which this gives the lock
                // screen's.
                try properties.setBoolean("SDL.window.create.wayland.surface_role_custom", true)
                // Made for the renderer from the start: SDL recreates a
                // window to suit a renderer, which would lose the role.
                if let api = renderingAPI {
                    try properties.setBoolean(api, true)
                }
            }
        } catch {
            print("Cacao: lock window not created: \(error)")
            return nil
        }
        guard let wlSurface = window.properties.pointer("SDL.window.wayland.surface"),
              let surface = WaylandLockSurface(lock: lock, window: window, wlSurface: wlSurface, screen: screen) else {
            print("Cacao: the compositor refused to lock the session")
            return nil
        }
        return (window, surface)
    }

    /// The window flag the renderer needs.
    private static var renderingAPI: String? {
        switch HostRuntime.rendererName {
        case "vulkan", "gpu": "SDL.window.create.vulkan"
        case "software": nil
        default: "SDL.window.create.opengl"
        }
    }
}

/// A window's surface as a lock screen's. SDL doesn't hear of its size,
/// which is its screen's, so it's applied to the SDL window here.
@MainActor
final class WaylandLockSurface {

    private var surface: OpaquePointer?

    private let window: SDLWindow

    /// Whether the compositor refused the lock, or took it away.
    var isClosed: Bool {
        WaylandSessionLock.isFinished
    }

    init?(lock: OpaquePointer, window: SDLWindow, wlSurface: UnsafeMutableRawPointer, screen: HostScreenID?) {
        self.window = window
        let context = Unmanaged.passUnretained(self).toOpaque()
        surface = cacao_wayland_lock_surface_create(lock, wlSurface, screen?.rawValue ?? 0, configureCallback, context)
        guard surface != nil else { return nil }
    }

    /// Removes the role, before SDL destroys the surface.
    func destroy() {
        cacao_wayland_lock_surface_destroy(surface)
        surface = nil
    }

    fileprivate func configure(width: UInt32, height: UInt32) {
        let size = (width: Int(width), height: Int(height))
        if size.width > 0, size.height > 0, size != window.size {
            window.size = size
        }
    }
}

/// Called on the main thread, as the host dispatches the queue (or creates
/// the surface).
private let configureCallback: CacaoLockConfigureCallback = { context, width, height in
    guard let context else { return }
    let address = UInt(bitPattern: context)
    MainActor.assumeIsolated {
        let surface = Unmanaged<WaylandLockSurface>.fromOpaque(UnsafeRawPointer(bitPattern: address)!).takeUnretainedValue()
        surface.configure(width: width, height: height)
    }
}
#endif
