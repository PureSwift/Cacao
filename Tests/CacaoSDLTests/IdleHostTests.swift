import CacaoCompositor
import CacaoRender
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Observation
import Testing
@testable import Cacao
@testable import CacaoHost
@testable import CacaoSDL

/// The loop sleeps until there's something to do, rather than waking each
/// frame to look.
@Suite struct HostWaitTests {

    @Test func waitsUntilTheDeadline() {
        #expect(HostRuntime.waitTimeout(until: 10.5, now: 10, longest: 1) == 500)
    }

    @Test func waitsNoLongerThanTheLongest() {
        #expect(HostRuntime.waitTimeout(until: nil, now: 10, longest: 0.25) == 250)
        #expect(HostRuntime.waitTimeout(until: 100, now: 10, longest: 0.25) == 250)
    }

    @Test func aPassedDeadlineDoesntWait() {
        #expect(HostRuntime.waitTimeout(until: 9, now: 10, longest: 1) == 0)
    }

    /// Rounded up, so the loop wakes after the deadline, not just before
    /// with nothing yet due.
    @Test func partsOfAMillisecondRoundUp() {
        #expect(HostRuntime.waitTimeout(until: 10.0101, now: 10, longest: 1) == 11)
    }
}

#if os(Linux)
@Suite(.serialized) struct HostWakeMonitorTests {

    /// Counts wakes from the monitor's thread.
    final class Wakes: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        let woke = DispatchSemaphore(value: 0)

        var count: Int { lock.withLock { value } }

        func wake() {
            lock.withLock { value += 1 }
            woke.signal()
        }
    }

    @Test func wakesWhenAWatchedDescriptorCanBeRead() throws {
        let wakes = Wakes()
        let monitor = try #require(HostWakeMonitor(watchesMainQueue: false) { wakes.wake() })
        defer { monitor.stop() }
        var ends: [Int32] = [0, 0]
        try #require(pipe(&ends) == 0)
        defer { ends.forEach { close($0) } }
        monitor.add(ends[0])
        // Nothing to read: no wake.
        #expect(wakes.woke.wait(timeout: .now() + 0.2) == .timedOut)
        var byte: UInt8 = 1
        #expect(write(ends[1], &byte, 1) == 1)
        #expect(wakes.woke.wait(timeout: .now() + 2) == .success)
    }

    /// What isn't read keeps waking the loop, but no more often than a
    /// frame: never faster than the loop it replaced.
    @Test func wakesNoFasterThanAFrame() throws {
        let wakes = Wakes()
        let monitor = try #require(HostWakeMonitor(watchesMainQueue: false) { wakes.wake() })
        var ends: [Int32] = [0, 0]
        try #require(pipe(&ends) == 0)
        defer { ends.forEach { close($0) } }
        var byte: UInt8 = 1
        _ = write(ends[1], &byte, 1)
        monitor.add(ends[0])
        Thread.sleep(forTimeInterval: 0.5)
        monitor.stop()
        let count = wakes.count
        #expect(count >= 1)
        // A frame's worth at most, with room for a busy machine; spinning
        // would be thousands.
        #expect(count <= 2 * Int(0.5 / HostWakeMonitor.shortestInterval))
    }

    /// The main queue's handle comes from libdispatch, which the monitor
    /// asks for by name. It's called only in apps: a test runner runs the
    /// main queue with `dispatch_main`, which closes it.
    @Test func libdispatchHasTheMainQueuesHandle() {
        #expect(dlsym(nil, "_dispatch_get_main_queue_handle_4CF") != nil)
    }

    @Test func stopsAndCanStopAgain() throws {
        let monitor = try #require(HostWakeMonitor(watchesMainQueue: false) { })
        monitor.stop()
        monitor.stop()
    }
}
#endif

/// A window's scene says when it has something to do, and when it next
/// changes by itself.
@MainActor
@Suite(.serialized) struct WindowSceneIdleTests {

    @Observable
    @MainActor
    final class Model {
        var text = "One"
    }

    struct Label: View {
        let model: Model
        var body: some View {
            Text(model.text)
        }
    }

    /// Runs `body` with a hidden window showing a view, on SDL's offscreen
    /// driver; nothing where there's no such window.
    private func withScene(_ view: some View, _ body: (WindowScene, HostWindow) throws -> Void) throws {
        setenv("SDL_VIDEO_DRIVER", "offscreen", 1)
        try HostRuntime.withVideo {
            let textEngine = SilicaTextEngine()
            guard let window = HostWindow(title: "Idle", size: CGSize(width: 300, height: 200), textEngine: textEngine, isHidden: true) else {
                return
            }
            defer { window.close() }
            let description = WindowDescription(title: "Idle", rootView: AnyView(view))
            let scene = WindowScene(description: description, window: window, textEngine: textEngine)
            window.scene = scene
            try body(scene, window)
        }
    }

    /// Updates and draws the scene, as a frame does.
    private func frame(_ scene: WindowScene, at time: Double) {
        _ = scene.update(HostFrame(time: time, size: CGSize(width: 300, height: 200), scale: 1))
        _ = scene.displayList()
    }

    @Test func aSettledSceneHasNothingToDo() throws {
        try withScene(Text("Idle")) { scene, _ in
            #expect(scene.needsUpdate(at: 0))
            frame(scene, at: 0.1)
            frame(scene, at: 0.2)
            #expect(!scene.isAnimating)
            #expect(!scene.needsUpdate(at: 0.3))
            #expect(scene.nextUpdateTime == nil)
        }
    }

    @Test func inputGivesItSomethingToDo() throws {
        try withScene(Text("Idle")) { scene, _ in
            frame(scene, at: 0.1)
            frame(scene, at: 0.2)
            #expect(!scene.needsUpdate(at: 0.3))
            scene.handle(.hover(at: CGPoint(x: 10, y: 10)), time: 0.3)
            #expect(scene.needsUpdate(at: 0.3))
            frame(scene, at: 0.3)
            #expect(!scene.needsUpdate(at: 0.4))
        }
    }

    @Test func inputMovesTheGraphsClock() throws {
        try withScene(Text("Idle")) { scene, _ in
            frame(scene, at: 0.1)
            scene.handle(.hover(at: CGPoint(x: 10, y: 10)), time: 5)
            #expect(scene.graph.time == 5)
        }
    }

    /// Tasks, timers and menu actions run at the time the loop woke, not
    /// the last update's, though an idle window skipped updates since.
    @Test func theClockMovesWithoutUpdates() throws {
        try withScene(Text("Idle")) { scene, _ in
            frame(scene, at: 0.1)
            scene.advanceClock(to: 7)
            #expect(scene.graph.time == 7)
            // Never back.
            scene.advanceClock(to: 3)
            #expect(scene.graph.time == 7)
        }
    }

    @Test func aStateChangeGivesItSomethingToDo() throws {
        let model = Model()
        try withScene(Label(model: model)) { scene, _ in
            frame(scene, at: 0.1)
            frame(scene, at: 0.2)
            #expect(!scene.needsUpdate(at: 0.3))
            model.text = "Two"
            #expect(scene.needsUpdate(at: 0.3))
        }
    }

    @Test func aTimelineSaysWhenItTicks() throws {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        try withScene(TimelineView(.periodic(from: start, by: 1)) { _ in Text("Tick") }) { scene, _ in
            frame(scene, at: 0)
            frame(scene, at: 0.1)
            let next = try #require(scene.nextUpdateTime)
            #expect(!scene.needsUpdate(at: next - 0.01))
            #expect(scene.needsUpdate(at: next))
        }
    }

    @Test func anIdleWindowIsLeftAlone() throws {
        try withScene(Text("Idle")) { scene, window in
            window.frame(now: 0.1)
            window.frame(now: 0.2)
            let resolves = scene.graph.statistics.resolves
            let layouts = scene.graph.statistics.layouts
            let time = scene.graph.time
            window.frame(now: 0.3)
            #expect(scene.graph.time == time)
            #expect(scene.graph.statistics.resolves == resolves)
            #expect(scene.graph.statistics.layouts == layouts)
            // Though not for longer than a while.
            window.frame(now: 0.2 + HostWindow.longestIdle)
            #expect(scene.graph.time == 0.2 + HostWindow.longestIdle)
        }
    }
}
