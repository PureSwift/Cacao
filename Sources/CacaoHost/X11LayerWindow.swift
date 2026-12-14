//
//  X11LayerWindow.swift
//  CacaoHost
//
//  Created by Alsey Coleman Miller on 12/14/26.
//

#if os(Linux)
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Glibc
import SDL3Swift
internal import CSDL3

/// Windows placed in a layer of the screen when SDL uses X11: X11 has no
/// layers, so the window says what it is in the properties window managers
/// read (EWMH): a dock, kept above the other windows (or below them, or a
/// desktop's), on every workspace, out of the task bar, and keeping its
/// strip of the screen's edge from other windows. It's placed at the edges
/// it's anchored to, spanning the screen between opposite ones.
///
/// Xlib is opened when SDL uses X11, so Cacao doesn't link it.
@MainActor
enum X11LayerWindow {

    /// Makes an SDL window that window managers keep in the layer, sized and
    /// placed for the screen. Returns nil where SDL doesn't use X11.
    static func makeWindow(title: String, size: CGSize, options: HostLayerSurface) -> SDLWindow? {
        guard SDL.currentVideoDriver == "x11", options.layer != .sessionLock, let xlib = Xlib.shared else { return nil }
        // The screen's bounds, which the window is placed in.
        var bounds = SDL_Rect()
        let display = SDL_GetPrimaryDisplay()
        guard display != 0, SDL_GetDisplayBounds(display, &bounds), bounds.w > 0, bounds.h > 0 else { return nil }
        let frame = options.frame(size: size, in: CGRect(x: CGFloat(bounds.x), y: CGFloat(bounds.y),
                                                         width: CGFloat(bounds.w), height: CGFloat(bounds.h)))
        let window: SDLWindow
        do {
            window = try SDLWindow { properties throws(SDLError) in
                try properties.setString("SDL.window.create.title", title)
                try properties.setNumber("SDL.window.create.x", Int64(frame.minX))
                try properties.setNumber("SDL.window.create.y", Int64(frame.minY))
                try properties.setNumber("SDL.window.create.width", Int64(max(frame.width, 1)))
                try properties.setNumber("SDL.window.create.height", Int64(max(frame.height, 1)))
                try properties.setBoolean("SDL.window.create.high_pixel_density", true)
                try properties.setBoolean("SDL.window.create.borderless", true)
                // Hidden until it says what it is: window managers read the
                // window's type when it's mapped.
                try properties.setBoolean("SDL.window.create.hidden", true)
                if !options.isOpaque {
                    try properties.setBoolean("SDL.window.create.transparent", true)
                }
                // Made for the renderer from the start: SDL recreates a
                // window to suit a renderer, which would lose the properties.
                if let api = renderingAPI {
                    try properties.setBoolean(api, true)
                }
            }
        } catch {
            print("Cacao: layer window not created: \(error)")
            return nil
        }
        let windowProperties = window.properties
        guard let xDisplay = windowProperties.pointer("SDL.window.x11.display") else { return nil }
        let xWindow = UInt(windowProperties.number("SDL.window.x11.window"))
        guard xWindow != 0 else { return nil }
        xlib.describe(window: xWindow, on: xDisplay, options: options, frame: frame, root: rootBounds,
                      scale: CGFloat(SDL_GetDisplayContentScale(display)))
        SDL_ShowWindow(window.unsafePointer)
        // Some window managers place a window as it's mapped.
        SDL_SetWindowPosition(window.unsafePointer, Int32(frame.minX), Int32(frame.minY))
        return window
    }

    /// The root window's bounds, which every screen's are in: struts are
    /// measured from its edges.
    private static var rootBounds: CGRect {
        var count: Int32 = 0
        guard let displays = SDL_GetDisplays(&count) else { return .zero }
        defer { SDL_free(displays) }
        var union = CGRect.null
        for index in 0 ..< Int(count) {
            var rect = SDL_Rect()
            if SDL_GetDisplayBounds(displays[index], &rect) {
                union = union.union(CGRect(x: CGFloat(rect.x), y: CGFloat(rect.y), width: CGFloat(rect.w), height: CGFloat(rect.h)))
            }
        }
        return union.isNull ? .zero : union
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

extension HostLayerSurface {

    /// Where the window goes on a screen: against the edges it's anchored
    /// to, less the margins, spanning the screen between opposite ones, and
    /// centered along an axis anchored at neither end.
    func frame(size: CGSize, in screen: CGRect) -> CGRect {
        var frame = CGRect(origin: .zero, size: size)
        switch (edges.contains(.left), edges.contains(.right)) {
        case (true, true):
            frame.origin.x = screen.minX + margins.left
            frame.size.width = screen.width - margins.left - margins.right
        case (true, false):
            frame.origin.x = screen.minX + margins.left
        case (false, true):
            frame.origin.x = screen.maxX - margins.right - size.width
        case (false, false):
            frame.origin.x = screen.midX - size.width / 2
        }
        switch (edges.contains(.top), edges.contains(.bottom)) {
        case (true, true):
            frame.origin.y = screen.minY + margins.top
            frame.size.height = screen.height - margins.top - margins.bottom
        case (true, false):
            frame.origin.y = screen.minY + margins.top
        case (false, true):
            frame.origin.y = screen.maxY - margins.bottom - size.height
        case (false, false):
            frame.origin.y = screen.midY - size.height / 2
        }
        return frame.integral
    }

    /// The edge whose strip the window keeps, if it keeps one: the edge
    /// it's anchored to alone, or the one it's anchored to with both of the
    /// edges beside it, as layer shells choose.
    var exclusiveEdge: Edges? {
        guard exclusiveZone > 0 else { return nil }
        for edge in [Edges.top, .bottom, .left, .right] where edges.contains(edge) {
            let opposite: Edges = switch edge {
            case .top: .bottom
            case .bottom: .top
            case .left: .right
            default: .left
            }
            if !edges.contains(opposite) { return edge }
        }
        return nil
    }
}

/// The few Xlib functions the window's properties need, from libX11.
@MainActor
private final class Xlib {

    typealias InternAtom = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?, Int32) -> UInt
    typealias ChangeProperty = @convention(c) (UnsafeMutableRawPointer?, UInt, UInt, UInt, Int32, Int32,
                                               UnsafePointer<UInt8>?, Int32) -> Int32
    typealias SetWMHints = @convention(c) (UnsafeMutableRawPointer?, UInt, UnsafeMutableRawPointer?) -> Int32
    typealias Flush = @convention(c) (UnsafeMutableRawPointer?) -> Int32

    let internAtom: InternAtom
    let changeProperty: ChangeProperty
    let flush: Flush

    static let shared: Xlib? = {
        guard let library = dlopen("libX11.so.6", RTLD_NOW | RTLD_GLOBAL) else { return nil }
        func function<T>(_ name: String, as type: T.Type) -> T? {
            dlsym(library, name).map { unsafeBitCast($0, to: type) }
        }
        guard let internAtom = function("XInternAtom", as: InternAtom.self),
              let changeProperty = function("XChangeProperty", as: ChangeProperty.self),
              let flush = function("XFlush", as: Flush.self) else { return nil }
        return Xlib(internAtom: internAtom, changeProperty: changeProperty, flush: flush)
    }()

    private init(internAtom: @escaping InternAtom, changeProperty: @escaping ChangeProperty, flush: @escaping Flush) {
        self.internAtom = internAtom
        self.changeProperty = changeProperty
        self.flush = flush
    }

    // Xlib's constants.
    private static let propModeReplace: Int32 = 0
    private static let xaAtom: UInt = 4
    private static let xaCardinal: UInt = 6

    /// Says in the window's properties what it is, before it's mapped.
    func describe(window: UInt, on display: UnsafeMutableRawPointer, options: HostLayerSurface,
                  frame: CGRect, root: CGRect, scale: CGFloat) {
        func atom(_ name: String) -> UInt { internAtom(display, name, 0) }
        func set(_ property: String, type: UInt, _ values: [UInt]) {
            // Format 32 properties are longs in Xlib's memory.
            values.withUnsafeBufferPointer { buffer in
                buffer.baseAddress!.withMemoryRebound(to: UInt8.self, capacity: values.count * MemoryLayout<UInt>.size) {
                    _ = changeProperty(display, window, atom(property), type, 32, Self.propModeReplace, $0, Int32(values.count))
                }
            }
        }
        let type = options.layer == .background ? "_NET_WM_WINDOW_TYPE_DESKTOP" : "_NET_WM_WINDOW_TYPE_DOCK"
        set("_NET_WM_WINDOW_TYPE", type: Self.xaAtom, [atom(type)])
        var states = ["_NET_WM_STATE_STICKY", "_NET_WM_STATE_SKIP_TASKBAR", "_NET_WM_STATE_SKIP_PAGER"]
        switch options.layer {
        case .top, .overlay, .sessionLock: states.append("_NET_WM_STATE_ABOVE")
        case .bottom, .background: states.append("_NET_WM_STATE_BELOW")
        }
        set("_NET_WM_STATE", type: Self.xaAtom, states.map(atom))
        // On every workspace.
        set("_NET_WM_DESKTOP", type: Self.xaCardinal, [0xFFFF_FFFF])
        // The strip it keeps, in the root window's pixels from its edges:
        // left, right, top, bottom, then where along each edge.
        if let edge = options.exclusiveEdge {
            let zone = UInt((options.exclusiveZone * max(scale, 1)).rounded())
            var strut = [UInt](repeating: 0, count: 12)
            let start = { (value: CGFloat) in UInt(max(value, 0)) }
            let end = { (value: CGFloat) in UInt(max(value - 1, 0)) }
            switch edge {
            case .left:
                strut[0] = UInt(frame.minX - root.minX) + zone
                (strut[4], strut[5]) = (start(frame.minY), end(frame.maxY))
            case .right:
                strut[1] = UInt(root.maxX - frame.maxX) + zone
                (strut[6], strut[7]) = (start(frame.minY), end(frame.maxY))
            case .top:
                strut[2] = UInt(frame.minY - root.minY) + zone
                (strut[8], strut[9]) = (start(frame.minX), end(frame.maxX))
            default:
                strut[3] = UInt(root.maxY - frame.maxY) + zone
                (strut[10], strut[11]) = (start(frame.minX), end(frame.maxX))
            }
            set("_NET_WM_STRUT_PARTIAL", type: Self.xaCardinal, strut)
            set("_NET_WM_STRUT", type: Self.xaCardinal, Array(strut[0 ..< 4]))
        }
        _ = flush(display)
    }
}
#endif
