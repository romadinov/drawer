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
