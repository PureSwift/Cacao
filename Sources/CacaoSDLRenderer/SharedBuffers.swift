//
//  SharedBuffers.swift
//  CacaoSDLRenderer
//
//  Created by Alsey Coleman Miller on 11/19/26.
//

import Foundation
import CacaoRender
import SDL3Swift

/// Imports an external surface's shared GPU buffers (dma-bufs) as SDL
/// textures, so their frames are drawn without passing through the CPU.
///
/// Each buffer becomes an EGL image bound to the GL texture of a new SDL
/// texture, in SDL's context. This needs SDL's OpenGL ES 2 renderer
/// (`HostRuntime.rendererName = "opengles2"`) and the host's EGL to import
/// dma-bufs; anywhere else nothing is imported, and the surface's producer
/// publishes pixels instead.
@MainActor
enum SharedBuffers {

    struct Imported {
        var texture: SDLTexture
        /// The EGL image, destroyed with the texture.
        var image: UnsafeMutableRawPointer?
    }

    #if os(Linux)

    typealias Pointer = UnsafeMutableRawPointer

    private static var loaded: Bool?
    private static var getCurrentDisplay: (@convention(c) () -> Pointer?)!
    private static var createImage: (@convention(c) (Pointer?, Pointer?, UInt32, Pointer?, UnsafePointer<Int32>?) -> Pointer?)!
    private static var destroyImage: (@convention(c) (Pointer?, Pointer?) -> UInt32)!
    private static var getIntegerv: (@convention(c) (UInt32, UnsafeMutablePointer<Int32>?) -> Void)!
    private static var bindTexture: (@convention(c) (UInt32, UInt32) -> Void)!
    private static var imageTargetTexture: (@convention(c) (UInt32, Pointer?) -> Void)!
    private static var getError: (@convention(c) () -> UInt32)!
    private static var eglGetError: (@convention(c) () -> Int32)?

    /// Says, once for each reason, why a buffer a host that can import
    /// them was not imported: without it the frames are quietly copied.
    private static var reported: Set<String> = []
    private static func refuse(_ reason: String, _ buffer: ExternalSurface.Buffer) {
        guard reported.insert(reason).inserted else { return }
        let fourCC = String(decoding: withUnsafeBytes(of: buffer.fourCC.littleEndian) { Array($0) }, as: UTF8.self)
        let line = "CacaoSDLRenderer: shared buffer not imported: \(reason) (\(buffer.width)x\(buffer.height) \(fourCC), "
            + "stride \(buffer.stride), offset \(buffer.offset), modifier \(String(buffer.modifier, radix: 16)), fd \(buffer.fileDescriptor))\n"
        FileHandle.standardError.write(Data(line.utf8))
    }

    /// Binds EGL and OpenGL ES from the host's libraries, once; false where
    /// the host lacks any of the functions.
    private static func load() -> Bool {
        if let loaded { return loaded }
        var complete = true
        func bind<T>(_ library: Pointer?, _ name: String, _ fallback: ((UnsafePointer<CChar>) -> Pointer?)? = nil) -> T? {
            guard let symbol = library.flatMap({ dlsym($0, name) }) ?? fallback?(name) else {
                complete = false
                return nil
            }
            return unsafeBitCast(symbol, to: T.self)
        }
        let egl = dlopen("libEGL.so.1", RTLD_NOW), gles = dlopen("libGLESv2.so.2", RTLD_NOW)
        let procAddress: (@convention(c) (UnsafePointer<CChar>) -> Pointer?)? = bind(egl, "eglGetProcAddress")
        let extensionFunction: (UnsafePointer<CChar>) -> Pointer? = { procAddress?($0) }
        getCurrentDisplay = bind(egl, "eglGetCurrentDisplay")
        createImage = bind(egl, "eglCreateImageKHR", extensionFunction)
        destroyImage = bind(egl, "eglDestroyImageKHR", extensionFunction)
        getIntegerv = bind(gles, "glGetIntegerv")
        bindTexture = bind(gles, "glBindTexture")
        imageTargetTexture = bind(gles, "glEGLImageTargetTexture2DOES", extensionFunction)
        getError = bind(gles, "glGetError")
        eglGetError = egl.flatMap { dlsym($0, "eglGetError") }.map { unsafeBitCast($0, to: (@convention(c) () -> Int32).self) }
        loaded = complete
        return complete
    }

    /// The buffer imported: an EGL image of the dma-buf, bound to the GL
    /// texture of a new SDL texture, in SDL's context, whose bindings are
    /// left as they were. `nil` if the host or the renderer can't.
    static func importBuffer(_ buffer: ExternalSurface.Buffer, renderer: SDLRenderer) -> Imported? {
        guard buffer.fileDescriptor >= 0, load() else { return nil }
        // The texture comes first: making it is what makes SDL's context
        // current on this thread. SDL only does that as it runs its
        // commands, so a host that has drawn nothing yet this frame, or
        // whose app made a context of its own current, has none here.
        // Static access: SDL never writes to it.
        guard let texture = try? SDLTexture(
            renderer: renderer, format: .rgba32, access: .static, width: Int(buffer.width), height: Int(buffer.height)
        ) else {
            refuse("no SDL texture", buffer)
            return nil
        }
        // The texture's GL name, which only the OpenGL ES 2 renderer has.
        let name = texture.properties.number("SDL.texture.opengles2.texture")
        guard name != 0 else { return nil }
        guard let display = getCurrentDisplay() else {
            refuse("no current EGL display", buffer)
            return nil
        }
        // EGL_WIDTH, EGL_HEIGHT, EGL_LINUX_DRM_FOURCC_EXT, plane 0's fd,
        // offset and pitch, and its modifier when it has one.
        var attributes: [Int32] = [
            0x3057, buffer.width, 0x3056, buffer.height, 0x3271, Int32(bitPattern: buffer.fourCC),
            0x3272, buffer.fileDescriptor, 0x3273, buffer.offset, 0x3274, buffer.stride,
        ]
        if buffer.modifier != ExternalSurface.Buffer.noModifier {
            attributes += [
                0x3443, Int32(truncatingIfNeeded: buffer.modifier),
                0x3444, Int32(truncatingIfNeeded: buffer.modifier >> 32),
            ]
        }
        attributes.append(0x3038) // EGL_NONE
        // EGL_LINUX_DMA_BUF_EXT, with no context and no client buffer.
        guard let image = createImage(display, nil, 0x3270, nil, attributes) else {
            refuse("eglCreateImageKHR failed, EGL error 0x\(String(eglGetError?() ?? 0, radix: 16))", buffer)
            return nil
        }
        var previous: Int32 = 0
        getIntegerv(0x8069, &previous) // GL_TEXTURE_BINDING_2D
        while getError() != 0 { }
        bindTexture(0x0DE1, UInt32(name)) // GL_TEXTURE_2D
        imageTargetTexture(0x0DE1, image)
        let error = getError()
        bindTexture(0x0DE1, UInt32(previous))
        guard error == 0 else {
            refuse("glEGLImageTargetTexture2DOES failed, GL error 0x\(String(error, radix: 16))", buffer)
            _ = destroyImage(display, image)
            return nil
        }
        return Imported(texture: texture, image: image)
    }

    /// A frame in GPU buffers of its own imported: an EGL image of its
    /// planes, with its matrix and range, bound to the external texture of
    /// a new SDL texture, which SDL samples as RGB: the driver converts
    /// luma and chroma as it's read. `nil` if the host or the renderer
    /// can't, or the frame has more planes than EGL takes.
    static func importFrame(_ frame: ExternalSurface.PlanarFrame, renderer: SDLRenderer) -> Imported? {
        guard !frame.planes.isEmpty, frame.planes.count <= planeAttributes.count,
              frame.planes.allSatisfy({ $0.fileDescriptor >= 0 }), load() else { return nil }
        let display = getCurrentDisplay()
        // EGL_WIDTH, EGL_HEIGHT, EGL_LINUX_DRM_FOURCC_EXT.
        var attributes: [Int32] = [0x3057, frame.width, 0x3056, frame.height, 0x3271, Int32(bitPattern: frame.fourCC)]
        for (plane, names) in zip(frame.planes, planeAttributes) {
            attributes += [names.fd, plane.fileDescriptor, names.offset, plane.offset, names.pitch, plane.stride]
            if frame.modifier != ExternalSurface.Buffer.noModifier {
                attributes += [
                    names.modifierLow, Int32(truncatingIfNeeded: frame.modifier),
                    names.modifierHigh, Int32(truncatingIfNeeded: frame.modifier >> 32),
                ]
            }
        }
        // EGL_YUV_COLOR_SPACE_HINT_EXT: EGL_ITU_REC601_EXT, EGL_ITU_REC709_EXT
        // or EGL_ITU_REC2020_EXT.
        let matrix: Int32 = switch frame.matrix {
        case .bt601: 0x327F
        case .bt709: 0x3280
        case .bt2020: 0x3281
        }
        // EGL_SAMPLE_RANGE_HINT_EXT: EGL_YUV_FULL_RANGE_EXT or
        // EGL_YUV_NARROW_RANGE_EXT.
        attributes += [0x327B, matrix, 0x327C, frame.isFullRange ? 0x3282 : 0x3283]
        attributes.append(0x3038) // EGL_NONE
        // EGL_LINUX_DMA_BUF_EXT, with no context and no client buffer.
        guard let image = createImage(display, nil, 0x3270, nil, attributes) else { return nil }
        // An external texture (SDL_PIXELFORMAT_EXTERNAL_OES): what luma and
        // chroma can be sampled through. SDL gives it no storage of its own.
        guard let texture = try? SDLTexture(
            renderer: renderer, format: SDLPixelFormat.Format(rawValue: 0x2053_454F), access: .static,
            width: Int(frame.width), height: Int(frame.height)
        ) else {
            _ = destroyImage(display, image)
            return nil
        }
        let name = texture.properties.number("SDL.texture.opengles2.texture")
        guard name != 0 else {
            _ = destroyImage(display, image)
            return nil
        }
        var previous: Int32 = 0
        getIntegerv(0x8D67, &previous) // GL_TEXTURE_BINDING_EXTERNAL_OES
        while getError() != 0 { }
        bindTexture(0x8D65, UInt32(name)) // GL_TEXTURE_EXTERNAL_OES
        imageTargetTexture(0x8D65, image)
        let error = getError()
        bindTexture(0x8D65, UInt32(previous))
        guard error == 0 else {
            _ = destroyImage(display, image)
            return nil
        }
        return Imported(texture: texture, image: image)
    }

    /// EGL's attributes for each plane of a dma-buf image: its file
    /// descriptor, offset and pitch, and the two halves of its modifier.
    private static let planeAttributes: [(fd: Int32, offset: Int32, pitch: Int32, modifierLow: Int32, modifierHigh: Int32)] = [
        (0x3272, 0x3273, 0x3274, 0x3443, 0x3444),
        (0x3275, 0x3276, 0x3277, 0x3445, 0x3446),
        (0x3278, 0x3279, 0x327A, 0x3447, 0x3448),
    ]

    /// Destroys the EGL image of an imported buffer.
    static func destroyImage(_ image: UnsafeMutableRawPointer) {
        guard loaded == true else { return }
        _ = destroyImage(getCurrentDisplay(), image)
    }

    #else

    static func importFrame(_ frame: ExternalSurface.PlanarFrame, renderer: SDLRenderer) -> Imported? {
        nil
    }

    static func importBuffer(_ buffer: ExternalSurface.Buffer, renderer: SDLRenderer) -> Imported? {
        nil
    }

    static func destroyImage(_ image: UnsafeMutableRawPointer) { }

    #endif
}
