import Foundation

/// Writes a git graph back as Mermaid `gitGraph` text: commits in time order, with the `branch` and `checkout`
/// statements they need.
public enum GitGraphWriter {
    public static func write(_ parsed: ParsedDiagram) -> String {
        let git = parsed.git ?? GitInfo()
        var lines: [String] = []
        let mainOrder = git.branch(git.main)?.order ?? 0
        if parsed.title != nil || mainOrder != 0 {
            lines.append("---")
            if let t = parsed.title { lines.append("title: \(t)") }
            if mainOrder != 0 { lines += ["config:", "  gitGraph:", "    mainBranchOrder: " + (mainOrder == mainOrder.rounded() ? String(Int(mainOrder)) : String(mainOrder))] }
            lines.append("---")
        }
        switch git.orientation {
        case .topDown: lines.append("gitGraph TB:")
        case .bottomUp: lines.append("gitGraph BT:")
        default: lines.append("gitGraph")
        }
        let mainName = git.main
        var current = mainName
        var created: Set<String> = [mainName]
        func name(_ n: String) -> String { n.contains { $0.isWhitespace || $0 == ":" } ? "\"\(n)\"" : n }
        func branchLine(_ b: String) -> String {
            let order = git.branch(b)?.order.map { o in " order: " + (o == o.rounded() ? String(Int(o)) : String(o)) } ?? ""
            return "  branch \(name(b))" + order
        }
        func firstParent(_ id: String) -> String? {
            parsed.edges.first { $0.to == id && !git.mergeEdges.contains($0.id) && !git.cherryPickEdges.contains($0.id) }?.from
        }
        // Branches that start with no commit before them.
        for c in git.commits where !created.contains(c.branch) && firstParent(c.id) == nil {
            lines.append(branchLine(c.branch)); created.insert(c.branch); current = c.branch
        }
        for c in git.commits {
            if !created.contains(c.branch) {
                // Branch off the parent commit's branch.
                let base = firstParent(c.id).flatMap { git.commit($0)?.branch } ?? mainName
                if base != current { lines.append("  checkout \(name(base))") }
                lines.append(branchLine(c.branch))
                created.insert(c.branch)
                current = c.branch
            } else if c.branch != current {
                lines.append("  checkout \(name(c.branch))")
                current = c.branch
            }
            var attrs: [String] = []
            let title = parsed.node(c.id)?.title ?? ""
            switch c.type {
            case .merge:
                let other = parsed.edges.first { $0.to == c.id && git.mergeEdges.contains($0.id) }.flatMap { git.commit($0.from)?.branch } ?? mainName
                if !title.isEmpty { attrs.append("id: \"\(title)\"") }
                lines.append(("  merge \(name(other)) " + attrs.joined(separator: " ")).trimmingTrailing())
            case .cherryPick:
                let source = parsed.edges.first { $0.to == c.id && git.cherryPickEdges.contains($0.id) }?.from ?? ""
                lines.append("  cherry-pick id: \"\(source)\"" + c.tags.map { " tag: \"\($0)\"" }.joined())
                continue
            default:
                if !title.isEmpty { attrs.append("id: \"\(title)\"") }
                if c.type == .reverse { attrs.append("type: REVERSE") }
                if c.type == .highlight { attrs.append("type: HIGHLIGHT") }
                lines.append(("  commit " + attrs.joined(separator: " ")).trimmingTrailing())
            }
            if let tag = c.tags.first { lines[lines.count - 1] += " tag: \"\(tag)\"" }
        }
        for b in git.branches where !created.contains(b.name) {
            if current != mainName { lines.append("  checkout \(name(mainName))"); current = mainName }
            lines.append(branchLine(b.name))
            created.insert(b.name)
            current = b.name
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension GitGraphWriter {
    /// The same picture as a freeform diagram (PlantUML has no git graph): commits become small circles,
    /// branch names boxes, tags text, each in its lane's colour and at its place.
    public static func freeform(_ parsed: ParsedDiagram, language: SpecLanguage, measure: @escaping TextMeasurer = approximateMeasurer,
                                decorations: [Decoration] = []) -> DrawingState {
        let git = parsed.git ?? GitInfo()
        let geometry = GitGeometry(parsed: parsed, measure: measure)
        var ids: [String: String] = [:]
        var used = Set<String>()
        func newID(_ wanted: String) -> String {
            let base = SpecEmitter.baseID(wanted.isEmpty ? "c" : wanted)
            var id = base, n = 2
            while used.contains(id) { id = "\(base)\(n)"; n += 1 }
            used.insert(id)
            return id
        }
        var out = ParsedDiagram(family: .freeform, direction: .leftRight)
        out.title = parsed.title
        var state = DrawingState(language: language, spec: "")
        state.decorations = decorations
        for (i, b) in git.branches.enumerated() {
            let id = newID(b.name)
            ids[b.id] = id
            out.nodes.append(DiagramNode(id: id, kind: .box, title: b.name))
            let color = GitGeometry.color(lane: i)
            if let f = geometry.frames[b.id] {
                // Boxes need more room than the pills (padding), growing away from the lane.
                let w = (measure(b.name, .title, nil).width + 2 * Metrics.padding + 8).rounded(.up), h = max(f.size.height, 30)
                let x = git.orientation == .leftRight ? f.maxX - w : f.midX - w / 2
                state.layout[id] = NodeLayout(position: Point(x: x, y: (f.midY - h / 2).rounded()), size: Size(width: w, height: h))
            }
            state.styles[id] = ElementStyle(stroke: color, text: color)
            if let lane = geometry.lanes.first(where: { $0.name == b.name }) {
                var line = Decoration.line(from: lane.start, to: lane.end, straighten: false)
                line.style = ElementStyle(stroke: color, lineWidth: 1, dashed: true)
                state.decorations.insert(line, at: 0)
            }
        }
        for c in git.commits {
            let id = newID(parsed.node(c.id)?.title ?? "")
            ids[c.id] = id
            out.nodes.append(DiagramNode(id: id, kind: .circle, title: ""))
            let color = GitGeometry.color(lane: git.branchIndex(c.branch))
            if let f = geometry.frames[c.id] { state.layout[id] = NodeLayout(position: f.origin, size: f.size) }
            state.styles[id] = ElementStyle(fill: c.type == .merge ? "#FFFFFF" : color, stroke: color)
            let title = parsed.node(c.id)?.title ?? ""
            if let p = geometry.commits[c.id] {
                if !title.isEmpty {
                    state.decorations.append(Decoration(kind: .text, frame: Rect(x: p.x - 50, y: p.y + 14, width: 100, height: 18), text: title, fontSize: 11))
                }
                for tag in c.tags {
                    state.decorations.append(Decoration(kind: .text, frame: Rect(x: p.x - 40, y: p.y - 34, width: 80, height: 18), text: tag, fontSize: 11))
                }
            }
        }
        for e in parsed.edges {
            guard let from = ids[e.from], let to = ids[e.to] else { continue }
            var edge = DiagramEdge(id: "\(from)->\(to)", from: from, to: to, line: e.line, endMarker: e.endMarker)
            edge.endMarker = git.cherryPickEdges.contains(e.id) ? .arrow : .none
            out.edges.append(edge)
            // Keep the metro-map corners.
            if let path = geometry.paths[e.id], path.count > 2 { state.edgeLayout[edge.id] = EdgeLayout(waypoints: Array(path.dropFirst().dropLast())) }
            let lane = git.commit(git.mergeEdges.contains(e.id) || git.cherryPickEdges.contains(e.id) ? e.from : e.to)?.branch ?? git.main
            state.styles["edge:" + edge.id] = ElementStyle(stroke: GitGeometry.color(lane: git.branchIndex(lane)), lineWidth: 2)
        }
        state.spec = SpecGenerator.generate(out, language: language)
        return state
    }
}

private extension String {
    func trimmingTrailing() -> String {
        var s = self
        while s.last == " " { s.removeLast() }
        return s
    }
}
