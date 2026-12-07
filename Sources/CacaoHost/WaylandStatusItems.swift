//
//  WaylandStatusItems.swift
//  CacaoHost
//

#if os(Linux)
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import SDL3Swift
internal import CacaoWayland

/// The Cacao desktop's status item manager, which places a window under an
/// app's status item in the menu bar: bound on SDL's Wayland connection
/// when first asked.
@MainActor
enum WaylandStatusItems {

    private static var manager: OpaquePointer?

    /// Whether the compositor was asked, so a missing manager is asked once.
    private static var didBind = false

    /// The manager, if SDL uses Wayland and the compositor offers one.
    static var current: OpaquePointer? {
        if !didBind {
            didBind = true
            if SDL.currentVideoDriver == "wayland",
               let display = SDL.globalProperties.pointer("SDL.video.wayland.wl_display") {
                manager = cacao_wayland_status_item_manager_create(display)
            }
        }
        return manager
    }

    /// After the windows are closed.
    static func stop() {
        cacao_wayland_status_item_manager_destroy(manager)
        manager = nil
        didBind = false
    }
}

/// A window's place under a status item.
@MainActor
final class WaylandStatusItemWindow {

    private var window: OpaquePointer?

    /// Told when the user clicks somewhere else.
    var onDismiss: () -> Void

    /// Places a window, by its surface, under a status item's rectangle on
    /// the screens. Returns nil without a status item manager.
    init?(surface: UnsafeMutableRawPointer, anchor: CGRect, onDismiss: @escaping () -> Void) {
        guard let manager = WaylandStatusItems.current else { return nil }
        self.onDismiss = onDismiss
        // Unretained: `destroy` comes before this object goes.
        let context = Unmanaged.passUnretained(self).toOpaque()
        window = cacao_wayland_status_item_window_create(
            manager, surface,
            Int32(anchor.minX.rounded()), Int32(anchor.minY.rounded()),
            Int32(anchor.width.rounded()), Int32(anchor.height.rounded()),
            { context in
                guard let context else { return }
                // SDL reads the display's events on the main thread.
                MainActor.assumeIsolated {
                    Unmanaged<WaylandStatusItemWindow>.fromOpaque(context).takeUnretainedValue().onDismiss()
                }
            },
            context
        )
        if window == nil { return nil }
    }

    /// Moves the window under another rectangle.
    func setAnchor(_ anchor: CGRect) {
        cacao_wayland_status_item_window_set_anchor(
            window,
            Int32(anchor.minX.rounded()), Int32(anchor.minY.rounded()),
            Int32(anchor.width.rounded()), Int32(anchor.height.rounded())
        )
    }

    /// Makes the window ordinary again, before SDL destroys its surface.
    func destroy() {
        cacao_wayland_status_item_window_destroy(window)
        window = nil
    }
}
#endif
