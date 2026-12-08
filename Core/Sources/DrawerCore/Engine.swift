import Foundation

public enum ElementRef: Hashable, Sendable {
    case node(String)
    case edge(String)
    case decoration(UUID)
}

/// Pure operations on `DrawingState`. Every drawing-side change that affects
/// semantics goes through `SpecEditor`, so the spec text always stays the source of truth.
public enum Engine {
    /// Re-parses the spec and gives positions to any new nodes.
    @discardableResult
    public static func reconcile(_ state: inout DrawingState, measure: @escaping TextMeasurer = approximateMeasurer) -> ParsedDiagram {
        let parsed = SpecParser.parse(state.spec, language: state.language)
        // A git graph is laid out from its text alone.
        if parsed.family == .gitGraph { return parsed }
        let firstLayout = !parsed.nodes.isEmpty && parsed.nodes.allSatisfy { $0.kind.isGroup || state.layout[$0.id] == nil }
        let layout = AutoLayout.placeMissing(parsed, state: state, measure: measure)
        if layout != state.layout { state.layout = layout }
        if firstLayout { state.edgeLayout = AutoLayout.routeAroundObstacles(parsed, state: state, measure: measure) }
        return parsed
    }

    @discardableResult
    public static func addNode(_ state: inout DrawingState, kind: NodeKind, title: String, at point: Point, parent: String? = nil,
                               measure: @escaping TextMeasurer = approximateMeasurer) -> String {
        var editor = SpecEditor(spec: state.spec, language: state.language)
        var parent = parent
        if editor.parsed.family == .gitGraph, parent == nil {
            // A commit (or branch) put on a lane goes on that branch.
            let g = GitGeometry(parsed: editor.parsed, measure: measure)
            func distance(_ l: GitGeometry.Lane) -> Double { g.orientation == .leftRight ? abs(l.start.y - point.y) : abs(l.start.x - point.x) }
            if let lane = g.lanes.min(by: { distance($0) < distance($1) }), distance(lane) < GitGeometry.laneGap / 2 { parent = "branch:" + lane.name }
        }
        let id = editor.addNode(kind: kind, title: title, parent: parent)
        adopt(editor, into: &state)
        if editor.parsed.family == .gitGraph { return id }
        if let node = editor.parsed.node(id) {
            let size = DiagramGeometry.intrinsicSize(node, measure: measure)
            state.layout[id] = NodeLayout(position: Point(x: (point.x - size.width / 2).rounded(), y: (point.y - size.height / 2).rounded()),
                                          size: kind.isGroup ? Size(width: 260, height: 160) : nil)
        }
        reconcile(&state, measure: measure)
        return id
    }

    public static func addEdge(_ state: inout DrawingState, from: String, to: String, label: String? = nil, before: String? = nil,
                               measure: @escaping TextMeasurer = approximateMeasurer) {
        var editor = SpecEditor(spec: state.spec, language: state.language)
        editor.addEdge(from: from, to: to, label: label, before: before)
        adopt(editor, into: &state)
        reconcile(&state, measure: measure)
    }

    public static func delete(_ state: inout DrawingState, _ selection: Set<ElementRef>, measure: @escaping TextMeasurer = approximateMeasurer) {
        var nodes = Set<String>(), edges = Set<String>(), decorations = Set<UUID>()
        for ref in selection {
            switch ref {
            case let .node(id): nodes.insert(id)
            case let .edge(id): edges.insert(id)
            case let .decoration(id): decorations.insert(id)
            }
        }
        if !nodes.isEmpty || !edges.isEmpty {
            var editor = SpecEditor(spec: state.spec, language: state.language)
            editor.delete(nodes: nodes, edges: edges)
            adopt(editor, into: &state)
            for id in edges { state.edgeLayout[id] = nil }
        }
        state.decorations.removeAll { decorations.contains($0.id) }
        reconcile(&state, measure: measure)
    }

    /// Returns the node id after the edit (renaming an identifier changes it).
    @discardableResult
    public static func updateNode(_ state: inout DrawingState, id: String, _ edit: NodeEdit, measure: @escaping TextMeasurer = approximateMeasurer) -> String {
        var editor = SpecEditor(spec: state.spec, language: state.language)
        var edit = edit
        // A placeholder name ("Use Case") follows a change of kind ("Cloud") instead of contradicting it.
        if let kind = edit.kind, edit.title == nil, let node = editor.parsed.node(id), node.kind != kind,
           node.title == node.kind.displayName || (node.title == "Person" && [.actor, .person, .personExt].contains(node.kind)) {
            edit.title = kind.displayName
        }
        let before = editor.parsed.node(id)
        var newID = editor.update(node: id, edit)
        // An id that came from a placeholder name ("Container", "Container2") follows the real name ("Payments").
        if newID == id, let before, let title = edit.title, title != before.title, isPlaceholderID(id, title: before.title, kind: before.kind) {
            let candidate = editor.uniqueID(for: title)
            if candidate != id, editor.renameReferences(id, to: candidate) { newID = candidate }
        }
        adopt(editor, into: &state)
        if newID != id, editor.renames[id] == nil { migrateID(&state, from: id, to: newID) }
        // A user-sized node that changed content keeps its size; intrinsic ones re-measure automatically.
        reconcile(&state, measure: measure)
        return newID
    }

    public static func updateEdge(_ state: inout DrawingState, id: String, _ edit: EdgeEdit, measure: @escaping TextMeasurer = approximateMeasurer) {
        var editor = SpecEditor(spec: state.spec, language: state.language)
        let before = editor.parsed.edge(id)
        editor.update(edge: id, edit)
        adopt(editor, into: &state)
        if edit.reverse, let before {
            let newID = "\(before.to)->\(before.from)"
            if let l = state.edgeLayout.removeValue(forKey: id) {
                state.edgeLayout[newID] = EdgeLayout(waypoints: l.waypoints.reversed(), routing: l.routing, labelOffset: l.labelOffset)
            }
            if let s = state.styles.removeValue(forKey: "edge:" + id) { state.styles["edge:" + newID] = s }
        }
        reconcile(&state, measure: measure)
    }

    /// Takes an editor's text, moving layout and styles of elements whose id changed with it.
    public static func adopt(_ editor: SpecEditor, into state: inout DrawingState) {
        state.spec = editor.spec
        migrateIDs(&state, editor.renames)
    }

    /// Renames several ids at once (they may swap), via temporary names.
    static func migrateIDs(_ state: inout DrawingState, _ renames: [String: String]) {
        let changes = renames.filter { $0.key != $0.value }
        guard !changes.isEmpty else { return }
        for (old, new) in changes { migrateID(&state, from: old, to: "\u{1}" + new) }
        for new in changes.values { migrateID(&state, from: "\u{1}" + new, to: new) }
    }

    /// Text typed in the spec: an activity's id follows its text, so its position follows the edit.
    public static func followTextEdit(_ state: inout DrawingState, from old: ParsedDiagram) {
        guard state.language == .plantUML, old.family == .activity else { return }
        let new = SpecParser.parse(state.spec, language: state.language)
        guard new.family == .activity, new.nodes.count == old.nodes.count else { return }
        var map: [String: String] = [:]
        for (a, b) in zip(old.nodes, new.nodes) where a.kind == b.kind && a.id != b.id && state.layout[b.id] == nil { map[a.id] = b.id }
        migrateIDs(&state, map)
    }

    static func isPlaceholderID(_ id: String, title: String, kind: NodeKind) -> Bool {
        let placeholder = title == kind.displayName || title == "Person"
        let base = title.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        return placeholder && id.range(of: "^" + NSRegularExpression.escapedPattern(for: base) + "[0-9]*$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func migrateID(_ state: inout DrawingState, from old: String, to new: String) {
        if let l = state.layout.removeValue(forKey: old) { state.layout[new] = l }
        if let s = state.styles.removeValue(forKey: old) { state.styles[new] = s }
        for (key, value) in state.edgeLayout {
            let parts = key.components(separatedBy: "->")
            guard parts.count == 2 else { continue }
            var from = parts[0], toAndSuffix = parts[1]
            var changed = false
            if from == old { from = new; changed = true }
            let suffixIndex = toAndSuffix.firstIndex(of: "#")
            let to = suffixIndex.map { String(toAndSuffix[..<$0]) } ?? toAndSuffix
            let suffix = suffixIndex.map { String(toAndSuffix[$0...]) } ?? ""
            if to == old { toAndSuffix = new + suffix; changed = true }
            if changed {
                state.edgeLayout.removeValue(forKey: key)
                state.edgeLayout["\(from)->\(toAndSuffix)"] = value
            }
        }
    }

    /// Moves nodes (groups carry their descendants) and decorations.
    public static func move(_ state: inout DrawingState, _ refs: Set<ElementRef>, by delta: Point, parsed: ParsedDiagram, measure: @escaping TextMeasurer = approximateMeasurer) {
        var nodeIDs = Set<String>()
        if parsed.family == .gitGraph {
            // Positions come from the text: dragging a branch across the lanes reorders them, dragging a commit
            // moves it to another branch or another point in time.
            moveGitBranch(&state, refs, by: delta, parsed: parsed, measure: measure)
        }
        for case let .node(id) in refs where parsed.family != .gitGraph {
            nodeIDs.insert(id)
            for d in parsed.descendants(of: id) { nodeIDs.insert(d.id) }
        }
        let geometry = DiagramGeometry(parsed: parsed, state: state, measure: measure)
        for id in nodeIDs {
            guard let frame = geometry.frames[id] else { continue }
            let isGroupWithChildren = parsed.node(id)?.kind.isGroup == true && !parsed.children(of: id).isEmpty
            // A group with children follows them, except for an explicit size it keeps (see DiagramGeometry).
            if isGroupWithChildren && state.layout[id]?.size == nil { continue }
            var l = state.layout[id] ?? NodeLayout(position: frame.origin)
            l.position = Point(x: (l.position.x + delta.x).rounded(), y: (l.position.y + delta.y).rounded())
            state.layout[id] = l
        }
        // Waypoints of edges whose both ends move travel along.
        for edge in parsed.edges where nodeIDs.contains(edge.from) && nodeIDs.contains(edge.to) {
            guard var l = state.edgeLayout[edge.id], !l.waypoints.isEmpty else { continue }
            l.waypoints = l.waypoints.map { Point(x: $0.x + delta.x, y: $0.y + delta.y) }
            state.edgeLayout[edge.id] = l
        }
        for i in state.decorations.indices {
            if refs.contains(.decoration(state.decorations[i].id)) {
                state.decorations[i].frame.origin.x += delta.x
                state.decorations[i].frame.origin.y += delta.y
            }
        }
    }

    static func moveGitBranch(_ state: inout DrawingState, _ refs: Set<ElementRef>, by delta: Point, parsed: ParsedDiagram, measure: @escaping TextMeasurer) {
        let nodes = refs.compactMap { if case let .node(id) = $0 { id } else { nil } }.sorted()
        if !nodes.contains(where: { $0.hasPrefix("branch:") }), let git = parsed.git,
           let id = git.commits.first(where: { nodes.contains($0.id) })?.id {
            return moveGitCommit(&state, id, by: delta, parsed: parsed, measure: measure)
        }
        guard let git = parsed.git, let id = nodes.first(where: { $0.hasPrefix("branch:") }),
              let name = parsed.node(id)?.title, let from = git.branches.firstIndex(where: { $0.name == name }) else { return }
        let g = GitGeometry(parsed: parsed, measure: measure)
        guard from < g.lanes.count else { return }
        let start = g.lanes[from].start
        guard let to = g.laneIndex(near: Point(x: start.x + delta.x, y: start.y + delta.y)), to != from else { return }
        var names = git.branches.map(\.name)
        names.insert(names.remove(at: from), at: to)
        var editor = SpecEditor(spec: state.spec, language: state.language)
        editor.reorderGitBranches(names)
        adopt(editor, into: &state)
    }

    static func moveGitCommit(_ state: inout DrawingState, _ id: String, by delta: Point, parsed: ParsedDiagram, measure: @escaping TextMeasurer) {
        guard let git = parsed.git else { return }
        let g = GitGeometry(parsed: parsed, measure: measure)
        guard let p = g.commits[id] else { return }
        let drop = Point(x: p.x + delta.x, y: p.y + delta.y)
        guard let lane = g.laneIndex(near: drop) else { return }
        // The step whose commit is nearest along the lanes.
        let along = { (q: Point) in g.orientation == .leftRight ? q.x : q.y }
        let steps = git.commits.compactMap { g.commits[$0.id].map(along) }
        guard let step = steps.indices.min(by: { abs(steps[$0] - along(drop)) < abs(steps[$1] - along(drop)) }) else { return }
        var editor = SpecEditor(spec: state.spec, language: state.language)
        editor.moveGitCommit(id, toStep: step, branch: g.lanes[lane].name)
        adopt(editor, into: &state)
    }

    public static func autoLayout(_ state: inout DrawingState, parsed: ParsedDiagram, measure: @escaping TextMeasurer = approximateMeasurer) {
        let positions = AutoLayout.layout(parsed, measure: measure)
        for (id, l) in positions {
            var existing = state.layout[id] ?? l
            existing.position = l.position
            existing.size = nil
            state.layout[id] = existing
        }
        state.edgeLayout = state.edgeLayout.mapValues { EdgeLayout(waypoints: [], routing: $0.routing, labelOffset: .zero) }
        state.edgeLayout = AutoLayout.routeAroundObstacles(parsed, state: state, measure: measure)
    }

    /// Rewrites the spec in another language, keeping ids so the layout survives.
    public static func convert(_ state: inout DrawingState, to language: SpecLanguage, parsed: ParsedDiagram) {
        guard language != state.language else { return }
        if parsed.family == .gitGraph {
            // PlantUML has no git graph: keep the picture as a freeform drawing.
            state = GitGraphWriter.freeform(parsed, language: language, decorations: state.decorations)
            return
        }
        state.spec = SpecGenerator.generate(parsed, language: language)
        state.language = language
        if parsed.family == .activity && language == .plantUML {
            // PlantUML activities have no ids: they come from the text.
            let order = ActivityWriter(nodes: parsed.nodes, edges: parsed.edges).write().order
            let map = SpecEditor.matchActivityIDs(order: order + parsed.nodes.map(\.id).filter { !order.contains($0) }, old: parsed.nodes,
                                                  new: SpecParser.parse(state.spec, language: language))
            migrateIDs(&state, map)
        }
    }
}

/// Generates a complete spec from a parsed model.
public enum SpecGenerator {
    public static func generate(_ parsed: ParsedDiagram, language: SpecLanguage) -> String {
        if parsed.family == .sequence { return generateSequence(parsed, language: language) }
        if parsed.family == .gitGraph { return GitGraphWriter.write(parsed) }
        if parsed.family == .activity && language == .plantUML {
            var lines = ["@startuml"]
            if let t = parsed.title { lines.append("title \(t)") }
            let body = ActivityWriter(nodes: parsed.nodes, edges: parsed.edges).write().text
            if !body.isEmpty { lines.append(body) }
            lines.append("@enduml")
            return lines.joined(separator: "\n") + "\n"
        }
        let emitter = SpecEmitter(language: language, family: parsed.family)
        var lines: [String] = []
        switch language {
        case .plantUML:
            lines.append("@startuml")
            if parsed.family == .c4 { lines.append("!include <C4/C4_Container>") }
            if let t = parsed.title { lines.append("title \(t)") }
            if parsed.direction.isHorizontal { lines.append("left to right direction") }
        case .mermaid:
            switch parsed.family {
            case .flowchart, .activity, .freeform: lines.append("flowchart " + (parsed.direction.isHorizontal ? "LR" : "TD"))
            case .classDiagram: lines.append("classDiagram")
            case .erDiagram: lines.append("erDiagram")
            case .c4: lines.append("C4Container")
            case .sequence: lines.append("sequenceDiagram")
            case .gitGraph: lines.append("gitGraph")
            }
            if let t = parsed.title { lines.append("  title \(t)") }
        }
        if parsed.family == .freeform { lines.append((language == .mermaid ? "  " : "") + SpecEmitter.freeformMarker(language)) }
        let baseIndent = language == .mermaid ? "  " : ""
        func emit(parent: String?, indent: String) {
            for node in parsed.nodes where node.parent == parent {
                if node.kind.isGroup {
                    lines.append(emitter.groupOpening(node, indent: indent))
                    emit(parent: node.id, indent: indent + "  ")
                    lines.append(emitter.groupClosing(indent: indent))
                } else {
                    lines.append(emitter.declaration(for: node, indent: indent))
                }
            }
        }
        emit(parent: nil, indent: baseIndent)
        for edge in parsed.edges {
            lines.append(emitter.edge(edge, fromKind: parsed.node(edge.from)?.kind, toKind: parsed.node(edge.to)?.kind, indent: baseIndent))
        }
        if language == .plantUML { lines.append("@enduml") }
        return lines.joined(separator: "\n") + "\n"
    }

    static func generateSequence(_ parsed: ParsedDiagram, language: SpecLanguage) -> String {
        let emitter = SpecEmitter(language: language, family: .sequence)
        let mermaid = language == .mermaid
        var lines: [String] = [mermaid ? "sequenceDiagram" : "@startuml"]
        let base = mermaid ? "  " : ""
        if let t = parsed.title { lines.append(base + "title \(t)") }
        let info = parsed.sequence ?? SequenceInfo()
        if info.autonumber { lines.append(base + "autonumber") }
        for node in parsed.nodes where !node.kind.isGroup { lines.append(emitter.declaration(for: node, indent: base)) }
        var depth = 0
        func indent() -> String { base + String(repeating: "  ", count: depth) }
        func text(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: mermaid ? "<br>" : "\\n") }
        for event in info.events {
            switch event.kind {
            case let .message(i, activate, deactivate):
                guard i < parsed.edges.count else { continue }
                lines.append(emitter.sequenceMessage(parsed.edges[i], activate: activate, deactivate: deactivate, indent: indent()))
            case let .note(t, participants, position):
                let target = participants.joined(separator: mermaid ? "," : ", ")
                let where_ = position == .over ? "over" : "\(position.rawValue) of"
                lines.append(indent() + (mermaid ? "Note \(where_) \(target): \(text(t))" : "note \(where_) \(target) : \(text(t))"))
            case let .divider(t):
                lines.append(indent() + (mermaid ? "%% == \(t) ==" : "== \(t) =="))
            case let .delay(t):
                lines.append(indent() + (mermaid ? "%% ...\(t ?? "")..." : "...\(t.map { "\($0)..." } ?? "")"))
            case .spacer:
                if !mermaid { lines.append(indent() + "|||") }
            case let .fragmentStart(kind, label):
                var k = kind
                if mermaid && ["group", "region"].contains(k) { k = "rect"; lines.append(indent() + "%% \(label)") }
                if !mermaid && ["rect", "region"].contains(k) { k = "group" }
                let showLabel = !(mermaid && k == "rect")
                lines.append(indent() + k + (showLabel && !label.isEmpty ? " \(label)" : (mermaid && k == "rect" ? " rgba(127,127,127,0.1)" : "")))
                depth += 1
            case let .fragmentElse(label):
                let k = mermaid ? "else" : "else"
                lines.append(base + String(repeating: "  ", count: max(depth - 1, 0)) + k + (label.isEmpty ? "" : " \(label)"))
            case .fragmentEnd:
                depth = max(depth - 1, 0)
                lines.append(indent() + "end")
            case let .activate(id):
                lines.append(indent() + "activate \(id)")
            case let .deactivate(id):
                lines.append(indent() + "deactivate \(id)")
            }
        }
        if !mermaid { lines.append("@enduml") }
        return lines.joined(separator: "\n") + "\n"
    }
}
