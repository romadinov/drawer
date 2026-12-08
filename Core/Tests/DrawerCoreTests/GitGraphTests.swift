import Testing
@testable import DrawerCore

struct GitGraphTests {
    let flow = DiagramTemplate.all.first { $0.name == "Git Flow" }!.spec

    func summary(_ p: ParsedDiagram) -> [String] {
        let git = p.git!
        return git.commits.map { c in
            let parents = p.edges.filter { $0.to == c.id }.map { git.commit($0.from)!.branch }.joined(separator: "+")
            return "\(c.branch):\(c.type.rawValue):\(p.node(c.id)!.title):\(parents):\(c.tags.joined())"
        }
    }

    @Test func readsBranchesCommitsAndMerges() {
        let p = SpecParser.parse(flow, language: .mermaid)
        #expect(p.family == .gitGraph)
        #expect(p.diagnostics.isEmpty, "\(p.diagnostics)")
        #expect(p.title == "Git Flow")
        let git = p.git!
        #expect(git.branches.map(\.name) == ["main", "develop", "feature/login", "hotfix"])
        #expect(git.commits.count == 10)
        #expect(p.nodes.filter { $0.kind == .gitBranch }.count == 4)
        // develop branches off main's first commit; the merge into develop has two parents.
        #expect(p.edges.contains { $0.from == "init" && $0.to == "setup" })
        let mergeFeature = git.commits.first { $0.type == .merge && $0.branch == "develop" }!
        #expect(p.edges.filter { $0.to == mergeFeature.id }.map(\.from).sorted() == ["setup", "validation"])
        #expect(git.commits.last!.tags == ["v1.1"])
        #expect(git.commit("fix crash")?.type == .highlight)
        #expect(git.head == "main")

        // Lanes: one row per branch, commits left to right in time order.
        let g = DiagramGeometry(parsed: p, state: DrawingState(language: .mermaid, spec: flow))
        let ys = Set(git.commits.filter { $0.branch == "develop" }.map { g.frames[$0.id]!.midY })
        #expect(ys.count == 1)
        let xs = git.commits.map { g.frames[$0.id]!.midX }
        #expect(xs == xs.sorted())
        #expect(g.frames["branch:main"] != nil)
        for e in p.edges { #expect(g.edgePath(e).count >= 2) }
    }

    @Test func writesTheSameHistory() {
        let p = SpecParser.parse(flow, language: .mermaid)
        let written = SpecGenerator.generate(p, language: .mermaid)
        let again = SpecParser.parse(written, language: .mermaid)
        #expect(again.diagnostics.isEmpty, "\(again.diagnostics)\n\(written)")
        #expect(summary(again) == summary(p), "\(written)")
    }

    @Test func problemsAreReported() {
        let p = SpecParser.parse("gitGraph\n  commit\n  checkout nowhere\n  merge main\n  frobnicate\n", language: .mermaid)
        #expect(p.diagnostics.count == 3, "\(p.diagnostics)")
        let tb = SpecParser.parse("gitGraph TB:\n  commit\n  commit\n", language: .mermaid)
        let g = DiagramGeometry(parsed: tb, state: DrawingState(language: .mermaid, spec: ""))
        #expect(g.frames["c1"]!.midX == g.frames["c2"]!.midX)
        #expect(g.frames["c1"]!.midY < g.frames["c2"]!.midY)
    }

    @Test func editsFromTheCanvas() {
        var state = DrawingState(language: .mermaid, spec: DiagramStarter.blankSpec(.gitGraph, language: .mermaid))
        Engine.reconcile(&state)
        let branch = Engine.addNode(&state, kind: .gitBranch, title: "Branch", at: Point(x: 0, y: 0))
        #expect(branch == "branch:feature", "\(state.spec)")
        // A commit dropped on the feature lane goes on feature.
        let parsed = SpecParser.parse(state.spec, language: .mermaid)
        let lane = GitGeometry(parsed: parsed, measure: approximateMeasurer).lanes.first { $0.name == "feature" }!
        let c = Engine.addNode(&state, kind: .commit, title: "Add login", at: Point(x: 300, y: lane.start.y + 5))
        #expect(c == "Add login")
        #expect(SpecParser.parse(state.spec, language: .mermaid).git?.commit(c)?.branch == "feature", "\(state.spec)")
        // A commit dropped on main goes on main (checking it out first).
        let m = Engine.addNode(&state, kind: .commit, title: "", at: Point(x: 300, y: 0))
        #expect(SpecParser.parse(state.spec, language: .mermaid).git?.commit(m)?.branch == "main", "\(state.spec)")
        // Connecting feature to main merges it.
        Engine.addEdge(&state, from: c, to: "branch:main")
        #expect(state.spec.hasSuffix("merge feature\n"), "\(state.spec)")
        var p = SpecParser.parse(state.spec, language: .mermaid)
        #expect(p.diagnostics.isEmpty, "\(p.diagnostics)\n\(state.spec)")
        // Renaming a branch renames it everywhere.
        let renamed = Engine.updateNode(&state, id: branch, NodeEdit(title: "feature/login"))
        #expect(renamed == "branch:feature/login")
        #expect(state.spec.contains("branch feature/login") && state.spec.contains("merge feature/login"), "\(state.spec)")
        // Renaming a commit sets its id.
        let first = SpecParser.parse(state.spec, language: .mermaid).git!.commits[0].id
        #expect(Engine.updateNode(&state, id: first, NodeEdit(title: "init")) == "init", "\(state.spec)")
        #expect(state.spec.contains("commit id: \"init\""))
        // Tag and type from the inspector.
        Engine.updateNode(&state, id: "init", NodeEdit(stereotype: .some("HIGHLIGHT"), technology: .some("v0.1")))
        #expect(state.spec.contains("commit id: \"init\" tag: \"v0.1\" type: HIGHLIGHT"), "\(state.spec)")
        Engine.updateNode(&state, id: "init", NodeEdit(stereotype: .some("NORMAL"), technology: .some(nil)))
        #expect(state.spec.contains("commit id: \"init\"\n"), "\(state.spec)")
        // Deleting the branch takes its commits and the merge with it.
        Engine.delete(&state, [.node(renamed)])
        p = SpecParser.parse(state.spec, language: .mermaid)
        #expect(p.diagnostics.isEmpty, "\(p.diagnostics)\n\(state.spec)")
        #expect(p.git!.branches.map(\.name) == ["main"], "\(state.spec)")
        #expect(p.git!.commits.allSatisfy { $0.type == .normal }, "\(state.spec)")
    }

    @Test func convertsToPlantUMLAsAFreeformDrawing() {
        var state = DrawingState(language: .mermaid, spec: flow)
        let parsed = Engine.reconcile(&state)
        Engine.convert(&state, to: .plantUML, parsed: parsed)
        let p = SpecParser.parse(state.spec, language: .plantUML)
        #expect(p.family == .freeform, "\(state.spec)")
        #expect(p.diagnostics.isEmpty, "\(p.diagnostics)")
        #expect(p.nodes.filter { $0.kind == .circle }.count == 10)
        #expect(p.edges.count == parsed.edges.count)
        #expect(p.nodes.allSatisfy { state.layout[$0.id] != nil })
    }
}

struct GitGraphRearrangeTests {
    let history = """
    gitGraph
      commit id: "a"
      branch dev
      commit id: "b"
      commit id: "c"
      checkout main
      commit id: "d"
      commit id: "e"
    """

    func parents(_ spec: String, of id: String) -> [String] {
        SpecParser.parse(spec, language: .mermaid).edges.filter { $0.to == id }.map(\.from).sorted()
    }

    @Test func lanesSortTheWayMermaidDoes() {
        // Unordered branches count as 0.<creation index>, so they come before ordered ones; main is 0 unless configured.
        let spec = "gitGraph\n  commit\n  branch b order: 1\n  commit\n  branch c\n  commit\n"
        #expect(SpecParser.parse(spec, language: .mermaid).git!.branches.map(\.name) == ["main", "c", "b"])
        let config = "---\nconfig:\n  gitGraph:\n    mainBranchOrder: 3\n---\n" + spec
        #expect(SpecParser.parse(config, language: .mermaid).git!.branches.map(\.name) == ["c", "b", "main"])
    }

    @Test func draggingABranchReordersTheLanes() {
        var state = DrawingState(language: .mermaid, spec: history)
        var parsed = Engine.reconcile(&state)
        let g = GitGeometry(parsed: parsed, measure: approximateMeasurer)
        // dev above main.
        Engine.move(&state, [.node("branch:dev")], by: Point(x: 0, y: -g.laneSpacing), parsed: parsed)
        parsed = SpecParser.parse(state.spec, language: .mermaid)
        #expect(parsed.git!.branches.map(\.name) == ["dev", "main"], "\(state.spec)")
        #expect(state.spec.contains("branch dev order: 1") && state.spec.contains("mainBranchOrder: 2"), "\(state.spec)")
        #expect(parsed.diagnostics.isEmpty)
        // And back: main needs no setting when it's first.
        Engine.move(&state, [.node("branch:main")], by: Point(x: 0, y: -g.laneSpacing), parsed: parsed)
        parsed = SpecParser.parse(state.spec, language: .mermaid)
        #expect(parsed.git!.branches.map(\.name) == ["main", "dev"], "\(state.spec)")
        #expect(!state.spec.contains("mainBranchOrder"), "\(state.spec)")
        // A small drag does nothing.
        let before = state.spec
        Engine.move(&state, [.node("branch:dev")], by: Point(x: 0, y: 12), parsed: parsed)
        #expect(state.spec == before)
    }

    @Test func mergesGoWhereTheyAreDrawn() {
        // c into d: the merge comes right after d, before e.
        var state = DrawingState(language: .mermaid, spec: history)
        Engine.addEdge(&state, from: "c", to: "d")
        var p = SpecParser.parse(state.spec, language: .mermaid)
        #expect(p.diagnostics.isEmpty, "\(p.diagnostics)\n\(state.spec)")
        let merge = p.git!.commits.first { $0.type == .merge }!
        #expect(parents(state.spec, of: merge.id) == ["c", "d"], "\(state.spec)")
        #expect(parents(state.spec, of: "e") == [merge.id], "\(state.spec)")

        // b into main's first commit: right after b (c doesn't exist yet), then back to dev.
        state = DrawingState(language: .mermaid, spec: history)
        Engine.addEdge(&state, from: "b", to: "a")
        p = SpecParser.parse(state.spec, language: .mermaid)
        #expect(p.diagnostics.isEmpty, "\(p.diagnostics)\n\(state.spec)")
        let m = p.git!.commits.first { $0.type == .merge }!
        #expect(m.branch == "main")
        #expect(parents(state.spec, of: m.id) == ["a", "b"], "\(state.spec)")
        #expect(p.git!.commit("c")!.branch == "dev" && parents(state.spec, of: "c") == ["b"], "\(state.spec)")
        #expect(parents(state.spec, of: "d") == [m.id], "\(state.spec)")

        // Main into dev, from a: a is still main's latest when c is made.
        state = DrawingState(language: .mermaid, spec: history)
        Engine.addEdge(&state, from: "a", to: "c")
        p = SpecParser.parse(state.spec, language: .mermaid)
        #expect(p.diagnostics.isEmpty, "\(p.diagnostics)\n\(state.spec)")
        let back = p.git!.commits.first { $0.type == .merge }!
        #expect(back.branch == "dev" && parents(state.spec, of: back.id) == ["a", "c"], "\(state.spec)")

        // A merge Mermaid would refuse (topic starts at b, so both are at the same commit) isn't made.
        let same = "gitGraph\n  commit id: \"a\"\n  branch dev\n  commit id: \"b\"\n  branch topic\n"
        state = DrawingState(language: .mermaid, spec: same)
        Engine.addEdge(&state, from: "b", to: "branch:topic")
        #expect(state.spec == same, "\(state.spec)")
    }
}

struct GitGraphCommitDragTests {
    let history = GitGraphRearrangeTests().history

    func drag(_ id: String, steps: Int, lanes: Int, in spec: String) -> String {
        var state = DrawingState(language: .mermaid, spec: spec)
        let parsed = Engine.reconcile(&state)
        let g = GitGeometry(parsed: parsed, measure: approximateMeasurer)
        Engine.move(&state, [.node(id)], by: Point(x: Double(steps) * GitGeometry.commitGap, y: Double(lanes) * g.laneSpacing), parsed: parsed)
        return state.spec
    }

    func order(_ spec: String) -> [String] {
        let p = SpecParser.parse(spec, language: .mermaid)
        #expect(p.diagnostics.isEmpty, "\(p.diagnostics)\n\(spec)")
        return p.git!.commits.map { "\(p.node($0.id)!.title)@\($0.branch)" }
    }

    @Test func alongTheLane() {
        // e before d.
        #expect(order(drag("e", steps: -1, lanes: 0, in: history)) == ["a@main", "b@dev", "c@dev", "e@main", "d@main"])
        // b after c.
        #expect(order(drag("b", steps: 1, lanes: 0, in: history)) == ["a@main", "c@dev", "b@dev", "d@main", "e@main"])
        // A nudge does nothing.
        #expect(drag("d", steps: 0, lanes: 0, in: history) == history)
    }

    @Test func toAnotherLane() {
        // d onto dev, same time.
        #expect(order(drag("d", steps: 0, lanes: 1, in: history)) == ["a@main", "b@dev", "c@dev", "d@dev", "e@main"])
        // c onto main, after e.
        #expect(order(drag("c", steps: 2, lanes: -1, in: history)) == ["a@main", "b@dev", "d@main", "e@main", "c@main"])
        // a onto dev: dev now starts empty from main, and a is made there.
        let moved = drag("a", steps: 0, lanes: 1, in: history)
        #expect(moved.hasPrefix("gitGraph\n  branch dev\n  commit id: \"a\""), "\(moved)")
        #expect(order(moved) == ["a@dev", "b@dev", "c@dev", "d@main", "e@main"])
    }
}
