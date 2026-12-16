import CacaoRender
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Observation
import Testing
@testable import Cacao

/// A window with nothing happening costs nothing each frame, and says when
/// it next changes by itself, so the host can sleep until then.
@Observable
@MainActor
final class IdleRows {
    var count = 5
    var generation = 0
}

@MainActor
@Suite struct IdleTests {

    /// Rows whose identities change with each generation.
    struct RowList: View {
        let rows: IdleRows
        var body: some View {
            VStack {
                ForEach(0..<rows.count, id: \.self) { index in
                    Text("Row \(index)").id("\(rows.generation)-\(index)")
                }
            }
        }
    }

    /// Many views, one of which animates its width when the model flips.
    struct ManyViews: View {
        let model: AnimationModel
        var body: some View {
            VStack {
                Color.red.frame(width: model.flag ? 200 : 100, height: 10)
                ForEach(0..<50, id: \.self) { index in
                    Text("Row \(index)")
                }
            }
        }
    }

    /// The nodes a frame at a time looks at for animations, in a window
    /// that doesn't lay out again: as a host's idle frame.
    private func steps(_ graph: ViewGraph, at time: Double) -> Int {
        let before = graph.statistics.animationSteps
        graph.advanceAnimations(to: time)
        return graph.statistics.animationSteps - before
    }

    @Test func idleFramesStepNoNodes() {
        let graph = layout(ManyViews(model: AnimationModel()))
        // The first frame lets go of what layout made and holds nothing.
        _ = steps(graph, at: 0.1)
        #expect(!graph.nodeAnimations.isEmpty)
        #expect(graph.animatingNodes.isEmpty)
        #expect(steps(graph, at: 0.2) == 0)
        #expect(steps(graph, at: 0.3) == 0)
        #expect(!graph.hasActiveAnimations)
    }

    @Test func runningAnimationsAreSteppedUntilTheyFinish() {
        let model = AnimationModel()
        let graph = layout(ManyViews(model: model))
        graph.advance(to: 0.1)
        withAnimation(.linear(duration: 1)) {
            model.flag = true
        }
        graph.settle()
        #expect(graph.hasActiveAnimations)
        // Only what moves, not the rows.
        let animating = graph.animatingNodes.count
        #expect(animating > 0 && animating < 10)
        _ = steps(graph, at: 0.5)
        #expect(steps(graph, at: 0.6) == animating)
        #expect(graph.hasActiveAnimations)
        _ = steps(graph, at: 1.2)
        #expect(!graph.hasActiveAnimations)
        #expect(graph.animatingNodes.isEmpty)
        #expect(steps(graph, at: 1.3) == 0)
        // It animates again from where it stopped.
        withAnimation(.linear(duration: 1)) {
            model.flag = false
        }
        graph.settle()
        #expect(graph.hasActiveAnimations)
        graph.advance(to: 1.8)
        let width = graph.colorItems.first?.frame.width ?? 0
        #expect(width > 100 && width < 200)
    }

    @Test func aRemovedAnimatingViewStopsBeingStepped() {
        struct Removable: View {
            let model: AnimationModel
            var body: some View {
                VStack {
                    if !model.flag {
                        Color.blue.frame(width: 40, height: 40)
                    }
                    Color.red.frame(width: model.flag ? 200 : 100, height: 10)
                }
            }
        }
        let model = AnimationModel()
        let graph = layout(Removable(model: model))
        graph.advance(to: 0.1)
        withAnimation(.linear(duration: 0.5)) {
            model.flag = true
        }
        graph.settle()
        graph.advance(to: 1)
        graph.advance(to: 1.1)
        #expect(!graph.hasActiveAnimations)
        #expect(graph.animatingNodes.isEmpty)
        #expect(graph.ghosts.isEmpty)
    }

    /// A graph that lays out without frames, as a status item's, keeps no
    /// more than its live nodes waiting to be stepped.
    @Test func unsteppedGraphsHoldOnlyLiveNodes() {
        let rows = IdleRows()
        let graph = layout(RowList(rows: rows))
        for generation in 1...20 {
            rows.generation = generation
            graph.settle()
        }
        #expect(graph.newAnimationNodes.count <= graph.nodeAnimations.count)
        #expect(graph.newAnimationNodes.allSatisfy { graph.nodeAnimations[$0] != nil })
    }

    @Test func nextDeadlineIsATimelinesNextTick() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        let now = start
        let graph = ViewGraph(rootView: EmptyView())
        graph.dateProvider = { now }
        graph.setRootView(TimelineView(.periodic(from: start, by: 1)) { _ in Text("Tick") })
        graph.layout(in: CGSize(width: 200, height: 100))
        #expect(!graph.hasActiveAnimations)
        #expect(graph.nextDeadline == 1)
    }

    @Test func nextDeadlineIsWhenHelpShows() {
        let graph = layout(Text("Hover").help("Tip"), width: 200, height: 100)
        #expect(graph.nextDeadline == nil)
        graph.advance(to: 5)
        let frame = graph.root.subtreeFrame
        graph.hover(at: CGPoint(x: frame.midX, y: frame.midY))
        #expect(graph.nextDeadline == 5 + ViewGraph.tooltipDelay)
        #expect(!graph.hasActiveAnimations)
        graph.advance(to: 5 + ViewGraph.tooltipDelay)
        #expect(graph.tooltip?.text == "Tip")
        #expect(graph.nextDeadline == nil)
    }

    @Test func anIdleGraphHasNoDeadline() {
        let graph = layout(ManyViews(model: AnimationModel()))
        graph.advance(to: 1)
        #expect(graph.nextDeadline == nil)
    }
}

@MainActor
@Suite struct SizeClassEnvironmentTests {

    @Test func onlyCacaosVariablesAreKept() {
        #expect(SizeClassPolicy.processEnvironment.keys.allSatisfy { $0.hasPrefix("CACAO_") })
        let process = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("CACAO_") }
        #expect(SizeClassPolicy.processEnvironment == process)
    }

    @Test func theDefaultIsTheProcessEnvironment() {
        for width in [CGFloat(300), 678, 1000] {
            #expect(SizeClassPolicy.horizontal(width: width)
                == SizeClassPolicy.horizontal(width: width, environment: ProcessInfo.processInfo.environment))
        }
    }

    @Test func theSameSizeChangesNothing() {
        let graph = layout(Text("Size"))
        graph.applySizeClasses(for: CGSize(width: 400, height: 300), environment: [:])
        graph.settle()
        let resolves = graph.statistics.resolves
        graph.applySizeClasses(for: CGSize(width: 400, height: 300), environment: [:])
        #expect(!graph.needsUpdate)
        #expect(graph.statistics.resolves == resolves)
    }
}

@MainActor
@Suite struct CommandMenusCacheTests {

    @Observable
    @MainActor
    final class Model {
        var title = "Run"
    }

    struct Window: View {
        let model: Model
        var body: some View {
            Text("Content")
                .background {
                    _CommandsLayer(menus: [
                        CommandMenuContent(name: "Tools", content: AnyView(Button(model.title) { }))
                    ])
                }
        }
    }

    @Test func menusAreMadeOnceUntilViewsChange() {
        let model = Model()
        let graph = layout(Window(model: model))
        let builds = graph.statistics.commandMenuBuilds
        #expect(graph.commandMenus().first?.items.map(\.title) == ["Run"])
        #expect(graph.commandMenus().first?.items.map(\.title) == ["Run"])
        #expect(graph.statistics.commandMenuBuilds == builds + 1)
        model.title = "Stop"
        graph.settle()
        #expect(graph.commandMenus().first?.items.map(\.title) == ["Stop"])
        #expect(graph.statistics.commandMenuBuilds == builds + 2)
    }
}
