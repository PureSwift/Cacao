import CacaoRender
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import Cacao
@testable import CacaoCompositor

@MainActor
@Suite struct ExternalSurfaceTests {

    private func make(_ surface: ExternalSurface, size: CGSize = CGSize(width: 100, height: 100)) -> (ViewGraph, Compositor, RecordingBackend) {
        let engine = SilicaTextEngine()
        let backend = RecordingBackend()
        let compositor = Compositor(backend: backend, textEngine: engine)
        let graph = ViewGraph(rootView: ExternalSurfaceView(surface, scale: 1), textEngine: engine)
        graph.layout(in: size)
        return (graph, compositor, backend)
    }

    private func publish(_ surface: ExternalSurface, width: Int = 4, height: Int = 2, rowOrder: ExternalSurface.RowOrder = .topFirst, isOpaque: Bool = false) {
        let pixels = [UInt8](repeating: 255, count: width * height * 4)
        pixels.withUnsafeBytes {
            surface.publish(pixels: $0, width: width, height: height, rowOrder: rowOrder, isOpaque: isOpaque)
        }
    }

    private func externalDraws(_ backend: RecordingBackend) -> [RecordingBackend.Command] {
        backend.commands.filter {
            if case .drawExternal = $0 { true } else { false }
        }
    }

    private func updates(_ backend: RecordingBackend) -> Int {
        backend.commands.filter {
            if case .updateExternal = $0 { true } else { false }
        }.count
    }

    // MARK: Pixels

    @Test func nothingIsDrawnBeforeAFrame() {
        let surface = ExternalSurface()
        let (graph, compositor, backend) = make(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(externalDraws(backend).isEmpty)
        #expect(!compositor.hasNewExternalFrames)
    }

    @Test func aFrameOfPixelsFillsTheViewsFrame() {
        let surface = ExternalSurface()
        publish(surface, rowOrder: .bottomFirst, isOpaque: true)
        let (graph, compositor, backend) = make(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 2)
        #expect(updates(backend) == 1)
        guard case let .drawExternal(_, rect, isOpaque, isFlipped)? = externalDraws(backend).first else {
            Issue.record("the frame wasn't drawn")
            return
        }
        #expect(rect == CGRect(x: 0, y: 0, width: 200, height: 200))
        #expect(isOpaque)
        #expect(isFlipped)
        #expect(compositor.lastFrame.externalFrames == 1)
    }

    @Test func theSameFrameIsNotUploadedTwice() {
        let surface = ExternalSurface()
        publish(surface)
        let (graph, compositor, backend) = make(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(updates(backend) == 0)
        #expect(externalDraws(backend).count == 1)
        #expect(compositor.lastFrame.externalFrames == 0)
    }

    @Test func aNewFrameUpdatesTheSameTexture() {
        let surface = ExternalSurface()
        publish(surface)
        let (graph, compositor, backend) = make(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        let textures = backend.liveTextures
        #expect(!compositor.hasNewExternalFrames)
        publish(surface)
        #expect(compositor.hasNewExternalFrames)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(updates(backend) == 1)
        #expect(backend.liveTextures == textures)
        #expect(!compositor.hasNewExternalFrames)
    }

    @Test func aFrameOfAnotherSizeReplacesTheTexture() {
        let surface = ExternalSurface()
        publish(surface)
        let (graph, compositor, backend) = make(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        let textures = backend.liveTextures
        publish(surface, width: 8, height: 8)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(backend.liveTextures.count == textures.count)
        #expect(backend.liveTextures != textures)
    }

    @Test func aSurfaceNoLongerShownReleasesItsTexture() {
        let surface = ExternalSurface()
        publish(surface)
        let (graph, compositor, backend) = make(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(!backend.liveTextures.isEmpty)
        compositor.render(DisplayList(), size: graph.size, scale: 1)
        #expect(backend.liveTextures.isEmpty)
        #expect(compositor.externalSurfaces.isEmpty)
    }

    @Test func publishingCallsTheHandlerOnThePublishingThread() async {
        let surface = ExternalSurface()
        let woken = Woken()
        surface.onPublish = { woken.count() }
        await Task.detached {
            let pixels = [UInt8](repeating: 0, count: 16)
            pixels.withUnsafeBytes { surface.publish(pixels: $0, width: 2, height: 2) }
        }.value
        #expect(woken.value == 1)
        #expect(surface.pixelSize == CGSize(width: 2, height: 2))
    }

    @Test func theViewTakesTheSurfacesSizeWhereUnspecified() {
        let surface = ExternalSurface()
        publish(surface, width: 40, height: 20)
        let graph = ViewGraph(rootView: ExternalSurfaceView(surface, scale: 2).fixedSize(), textEngine: SilicaTextEngine())
        graph.layout(in: CGSize(width: 100, height: 100))
        let item = graph.displayList().items.first
        #expect(item?.frame.size == CGSize(width: 20, height: 10))
    }

    // MARK: Shared buffers

    /// A surface with shared buffers that are only described: a compositor
    /// that imports them is the recording backend, which opens nothing.
    private func shared(count: Int = 3) -> ExternalSurface {
        ExternalSurface(buffers: (0..<count).map { _ in
            ExternalSurface.Buffer(fileDescriptor: -1, width: 64, height: 32, stride: 256, fourCC: 0x3432_4241)
        })
    }

    @Test func aSharedBufferIsImportedOnceAndDrawnFlipped() {
        let surface = shared()
        surface.publish(buffer: 1, isOpaque: true)
        let (graph, compositor, backend) = make(surface)
        backend.importsBuffers = true
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        let imported = backend.liveTextures
        #expect(imported.count == 1)
        guard case let .drawExternal(_, _, isOpaque, isFlipped)? = externalDraws(backend).first else {
            Issue.record("the buffer wasn't drawn")
            return
        }
        #expect(isOpaque)
        #expect(isFlipped)
        #expect(updates(backend) == 0)
        surface.publish(buffer: 1)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(backend.liveTextures == imported)
    }

    @Test func buffersInUseAreTheShownAndTheNewest() {
        let surface = shared()
        #expect(surface.buffersInUse == 0)
        surface.publish(buffer: 0)
        #expect(surface.buffersInUse == 0b001)
        #expect(surface.takeBuffer() == ExternalSurface.TakenBuffer(index: 0, frames: 1, isWaiting: false))
        surface.publish(buffer: 2)
        // Buffer 0 is on screen until the compositor takes buffer 2.
        #expect(surface.buffersInUse == 0b101)
        #expect(surface.takeBuffer()?.index == 2)
        #expect(surface.buffersInUse == 0b100)
    }

    @Test func aFrameIsShownOnlyOnceItsFenceSignals() throws {
        let surface = shared()
        surface.publish(buffer: 0)
        // A pipe stands in for the GPU's fence: readable once written to.
        var ends: [Int32] = [0, 0]
        #expect(pipe(&ends) == 0)
        defer { close(ends[1]) }
        surface.publish(buffer: 1, fence: ends[0])
        #expect(surface.buffersInUse == 0b011)
        let before = try #require(surface.takeBuffer())
        #expect(before.index == 0)
        #expect(before.isWaiting)
        #expect(surface.hasNewFrame)
        var byte: UInt8 = 1
        #expect(write(ends[1], &byte, 1) == 1)
        let after = try #require(surface.takeBuffer())
        #expect(after.index == 1)
        #expect(!after.isWaiting)
        #expect(!surface.hasNewFrame)
    }

    @Test func buffersThatCannotBeImportedFallBackToPixels() {
        let surface = shared()
        surface.publish(buffer: 0)
        let (graph, compositor, backend) = make(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(externalDraws(backend).isEmpty)
        // The producer learns of it, and publishes pixels.
        #expect(surface.buffersInUse == nil)
        #expect(!surface.usesBuffers)
        publish(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(updates(backend) == 1)
        #expect(externalDraws(backend).count == 1)
    }

    // MARK: Planar frames

    /// A frame as a decoder exports an NV12 picture, with descriptors that
    /// are never opened: the recording backend imports nothing real.
    private func planar(
        _ released: Woken, isOpaque: Bool = true, identifier: UInt64? = nil, stride: Int32 = 64
    ) -> ExternalSurface.PlanarFrame {
        ExternalSurface.PlanarFrame(
            planes: [.init(fileDescriptor: -1, stride: stride), .init(fileDescriptor: -1, offset: stride * 32, stride: stride)],
            width: 64, height: 32, matrix: .bt601, isOpaque: isOpaque, identifier: identifier,
            release: { released.count() }
        )
    }

    @Test func aPlanarFrameIsImportedOnceAndDrawn() {
        let surface = ExternalSurface()
        let first = Woken(), second = Woken()
        #expect(surface.publish(frame: planar(first)))
        #expect(surface.usesPlanarFrames)
        #expect(surface.pixelSize == CGSize(width: 64, height: 32))
        let (graph, compositor, backend) = make(surface)
        backend.importsBuffers = true
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        let imported = backend.liveTextures
        #expect(imported.count == 1)
        guard case let .drawExternal(_, _, isOpaque, isFlipped)? = externalDraws(backend).first else {
            Issue.record("the frame wasn't drawn")
            return
        }
        #expect(isOpaque)
        #expect(!isFlipped)
        #expect(updates(backend) == 0)
        #expect(!surface.hasNewFrame)
        // Drawn again, it's the same texture, and still the surface's.
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(backend.liveTextures == imported)
        #expect(first.value == 0)
        // The next frame takes its place: one texture, and the first frame
        // is the producer's again.
        #expect(surface.publish(frame: planar(second)))
        #expect(surface.hasNewFrame)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(backend.liveTextures.count == 1)
        #expect(backend.liveTextures != imported)
        #expect(first.value == 1)
        #expect(second.value == 0)
    }

    @Test func eachPlanarFrameIsReleasedOnce() {
        let released = [Woken(), Woken(), Woken()]
        do {
            let surface = ExternalSurface()
            surface.publish(frame: planar(released[0]))
            // Never taken: passed over for the next.
            surface.publish(frame: planar(released[1]))
            #expect(released.map(\.value) == [1, 0, 0])
            let taken = surface.takePlanarFrame()
            #expect(taken?.generation == 2)
            #expect(taken?.frames == 2)
            // Taken again, it's the same frame.
            #expect(surface.takePlanarFrame()?.generation == 2)
            surface.publish(frame: planar(released[2]))
            // Still shown, until the compositor takes the newer one.
            #expect(released.map(\.value) == [1, 0, 0])
            #expect(surface.takePlanarFrame()?.generation == 3)
            #expect(released.map(\.value) == [1, 1, 0])
        }
        // The surface gone, so is the frame it showed.
        #expect(released.map(\.value) == [1, 1, 1])
    }

    @Test func planarFramesThatCannotBeImportedFallBackToPixels() {
        let surface = ExternalSurface()
        let first = Woken(), second = Woken()
        surface.publish(frame: planar(first))
        let (graph, compositor, backend) = make(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(externalDraws(backend).isEmpty)
        #expect(backend.liveTextures.isEmpty)
        // The producer learns of it, has its frames back, and publishes
        // pixels.
        #expect(first.value == 1)
        #expect(!surface.acceptsPlanarFrames)
        #expect(!surface.publish(frame: planar(second)))
        #expect(second.value == 1)
        publish(surface)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(updates(backend) == 1)
        #expect(externalDraws(backend).count == 1)
    }

    @Test func pixelsTakeAPlanarFramesPlace() {
        let surface = ExternalSurface()
        let shown = Woken(), passedOver = Woken()
        surface.publish(frame: planar(shown))
        let (graph, compositor, backend) = make(surface)
        backend.importsBuffers = true
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        let imported = backend.liveTextures
        // A frame never shown goes as the pixels are published; the one on
        // screen, when the pixels are.
        surface.publish(frame: planar(passedOver))
        publish(surface, width: 4, height: 2)
        #expect(passedOver.value == 1)
        #expect(shown.value == 0)
        #expect(!surface.usesPlanarFrames)
        #expect(surface.pixelSize == CGSize(width: 4, height: 2))
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(shown.value == 1)
        #expect(updates(backend) == 1)
        #expect(backend.liveTextures.isDisjoint(with: imported))
        // And planar frames may follow the pixels.
        #expect(surface.acceptsPlanarFrames)
    }

    /// Shows a frame in the buffers with an identifier, and says which
    /// texture it was drawn from.
    private func show(
        _ identifier: UInt64?, stride: Int32 = 64,
        on surface: ExternalSurface, _ graph: ViewGraph, _ compositor: Compositor, _ backend: RecordingBackend
    ) -> TextureID? {
        surface.publish(frame: planar(Woken(), identifier: identifier, stride: stride))
        backend.commands.removeAll()
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        guard case let .drawExternal(texture, _, _, _)? = externalDraws(backend).first else { return nil }
        return texture
    }

    @Test func buffersThatComeAgainAreImportedOnce() throws {
        let surface = ExternalSurface()
        let released = Woken()
        surface.publish(frame: planar(released, identifier: 7))
        let (graph, compositor, backend) = make(surface)
        backend.importsBuffers = true
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        let first = try #require(backend.liveTextures.first)
        #expect(backend.liveTextures.count == 1)
        // Other buffers are imported beside them, and the first frame is
        // the producer's again, though its buffers stay imported.
        let second = try #require(show(8, on: surface, graph, compositor, backend))
        #expect(second != first)
        #expect(backend.liveTextures == [first, second])
        #expect(released.value == 1)
        // A new frame in the first buffers is drawn from what was imported.
        for _ in 0 ..< 3 {
            #expect(show(7, on: surface, graph, compositor, backend) == first)
            #expect(show(8, on: surface, graph, compositor, backend) == second)
        }
        #expect(backend.liveTextures == [first, second])
    }

    @Test func buffersWithAnotherLayoutAreImportedAgain() throws {
        let surface = ExternalSurface()
        surface.publish(frame: planar(Woken(), identifier: 7))
        let (graph, compositor, backend) = make(surface)
        backend.importsBuffers = true
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        let first = try #require(backend.liveTextures.first)
        let second = try #require(show(7, stride: 128, on: surface, graph, compositor, backend))
        #expect(second != first)
        #expect(backend.liveTextures == [second])
    }

    @Test func buffersNoFrameComesInAreForgotten() throws {
        let surface = ExternalSurface()
        surface.publish(frame: planar(Woken(), identifier: 1))
        let (graph, compositor, backend) = make(surface)
        backend.importsBuffers = true
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        let old = try #require(backend.liveTextures.first)
        // A decoder's pool, used in turn, stays imported.
        for frame in 0 ..< Compositor.planarImportLifetime {
            _ = show(UInt64(2 + frame % 4), on: surface, graph, compositor, backend)
        }
        #expect(backend.liveTextures.count == 5)
        #expect(backend.liveTextures.contains(old))
        _ = show(2, on: surface, graph, compositor, backend)
        #expect(backend.liveTextures.count == 4)
        #expect(!backend.liveTextures.contains(old))
        // A frame whose buffers can't be told apart is imported for
        // itself, and the pool is kept for the frames after it.
        let alone = try #require(show(nil, on: surface, graph, compositor, backend))
        #expect(backend.liveTextures.count == 5)
        let next = try #require(show(nil, on: surface, graph, compositor, backend))
        #expect(next != alone)
        #expect(!backend.liveTextures.contains(alone))
        _ = show(3, on: surface, graph, compositor, backend)
        #expect(backend.liveTextures.count == 4)
    }

    @Test func importedBuffersGoWithTheSurface() {
        let surface = ExternalSurface()
        surface.publish(frame: planar(Woken(), identifier: 1))
        let (graph, compositor, backend) = make(surface)
        backend.importsBuffers = true
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        _ = show(2, on: surface, graph, compositor, backend)
        #expect(backend.liveTextures.count == 2)
        // Pixels after them: both imports go.
        publish(surface, width: 4, height: 2)
        compositor.render(graph.displayList(), size: graph.size, scale: 1)
        #expect(backend.liveTextures.count == 1)
        #expect(updates(backend) >= 1)
    }
}

/// Counts calls from any thread.
private final class Woken: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    func count() {
        lock.lock()
        calls += 1
        lock.unlock()
    }
    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }
}
