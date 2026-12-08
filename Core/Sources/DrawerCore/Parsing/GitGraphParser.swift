import Foundation

/// Mermaid `gitGraph`: commits, branches, checkouts, merges and cherry-picks, in time order.
/// Commits become `.commit` nodes, branches `.gitBranch` nodes (their lane), parent links edges.
struct GitGraphParser {
    let lines: [SourceLine]
    let header: SourceLine
    let insertion: Int
    var mainBranch = "main"
    var mainOrder: Double = 0

    private var nodes: [DiagramNode] = []
    private var edges: [DiagramEdge] = []
    private var diagnostics: [Diagnostic] = []
    private var info = GitInfo()
    private var created: [String: Int] = [:]
    private var heads: [String: String] = [:]
    private var current = ""
    private var autoNumber = 0

    init(header: SourceLine, body: [SourceLine], insertion: Int, mainBranch: String = "main", mainOrder: Double = 0) {
        self.header = header
        lines = body
        self.insertion = insertion
        self.mainBranch = mainBranch
        self.mainOrder = mainOrder
    }

    static func orientation(_ header: String) -> Direction {
        let rest = header.dropFirst("gitGraph".count).trimmingCharacters(in: CharacterSet(charactersIn: " :"))
        switch rest.uppercased() {
        case "TB": return .topDown
        case "BT": return .bottomUp
        default: return .leftRight
        }
    }

    mutating func parse(title: String?) -> ParsedDiagram {
        info.orientation = Self.orientation(header.trimmed)
        info.main = mainBranch
        addBranch(mainBranch, order: mainOrder, line: nil, nameRange: nil)
        current = mainBranch
        for line in lines {
            let t = line.trimmed
            if t.isEmpty || t.hasPrefix("%%") || t.hasPrefix("accTitle") || t.hasPrefix("accDescr") || t == "}" { continue }
            let word = String(t.prefix { !$0.isWhitespace })
            switch word {
            case "commit": commit(line, type: .normal)
            case "branch": branch(line)
            case "checkout", "switch": checkout(line)
            case "merge": merge(line)
            case "cherry-pick": cherryPick(line)
            default:
                diagnostics.append(Diagnostic(line: line.number, message: "Unknown git graph statement '\(word)'. Use commit, branch, checkout, merge or cherry-pick."))
            }
        }
        info.head = current
        // Lanes as Mermaid sorts them: by `order:` (the main branch's is `mainBranchOrder`, 0 by default); a branch
        // without one counts as 0.<creation index>, which puts it before the ordered ones.
        info.branches = info.branches.enumerated().sorted { a, b in
            let oa = a.element.order ?? Double("0.\(a.offset)") ?? 0, ob = b.element.order ?? Double("0.\(b.offset)") ?? 0
            return oa == ob ? a.offset < b.offset : oa < ob
        }.map(\.element)
        var p = ParsedDiagram(family: .gitGraph, direction: info.orientation)
        p.title = title
        p.git = info
        // Branch lanes first (they sit behind their commits).
        let branchNodes = info.branches.compactMap { b in nodes.first { $0.id == b.id } }
        p.nodes = branchNodes + nodes.filter { $0.kind == .commit }
        p.edges = edges
        p.diagnostics = diagnostics
        p.insertionOffset = insertion
        return p
    }

    // MARK: Statements

    /// `key: "value"` / `key: VALUE` attributes after the statement word.
    private func attributes(_ line: SourceLine) -> [String: (value: String, range: NSRange)] {
        let regex = NSRegularExpression(#"(\w+)\s*:\s*(?:"([^"]*)"|([^\s"]+))"#)
        var result: [String: (String, NSRange)] = [:]
        for m in regex.matches(in: line.text, range: NSRange(location: 0, length: line.ns.length)) {
            let key = line.string(m.range(at: 1))
            let r = m.range(at: 2).location != NSNotFound ? m.range(at: 2) : m.range(at: 3)
            result[key] = (line.string(r), r)
        }
        return result
    }

    /// The branch name after the statement word: `branch develop`, `checkout "feature/x"`.
    private func name(_ line: SourceLine, after word: String) -> (String, NSRange)? {
        let regex = NSRegularExpression("^\\s*" + NSRegularExpression.escapedPattern(for: word) + #"\s+(?:"([^"]+)"|([^\s"]+))"#)
        guard let m = regex.firstMatch(in: line.text, range: NSRange(location: 0, length: line.ns.length)) else { return nil }
        let r = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
        let value = line.string(r)
        return value.contains(":") ? nil : (value, r)
    }

    private mutating func newID(_ explicit: String?) -> String {
        if let explicit, !explicit.isEmpty, !nodes.contains(where: { $0.id == explicit }) { return explicit }
        repeat { autoNumber += 1 } while nodes.contains { $0.id == "c\(autoNumber)" }
        return "c\(autoNumber)"
    }

    @discardableResult
    private mutating func addCommit(_ line: SourceLine, type: GitInfo.CommitType, parents: [String], attrs: [String: (value: String, range: NSRange)]) -> String {
        let explicit = attrs["id"]?.value
        if let explicit, nodes.contains(where: { $0.id == explicit }) {
            diagnostics.append(Diagnostic(line: line.number, message: "Commit id '\(explicit)' is used twice."))
        }
        let id = newID(explicit)
        var node = DiagramNode(id: id, kind: .commit, title: explicit ?? "")
        node.declarationSpan = line.span
        node.declarationIsStandalone = true
        node.referenceSpans = [line.span]
        node.titleIsIdentifier = explicit != nil
        if let r = attrs["id"]?.range { node.titleSpan = line.span(r) }
        node.parent = nil
        nodes.append(node)
        var commit = GitInfo.Commit(id: id, branch: current)
        commit.type = type
        if let typeValue = attrs["type"]?.value.uppercased() {
            switch typeValue {
            case "REVERSE": commit.type = .reverse
            case "HIGHLIGHT": commit.type = .highlight
            case "NORMAL": break
            default: diagnostics.append(Diagnostic(line: line.number, message: "Unknown commit type '\(typeValue)'. Use NORMAL, REVERSE or HIGHLIGHT."))
            }
        }
        commit.tags = attrs["tag"].map { [$0.value] } ?? []
        nodes[nodes.count - 1].technology = commit.tags.first
        commit.span = line.span
        commit.idSpan = node.titleSpan
        info.commits.append(commit)
        for (i, parent) in parents.enumerated() {
            var e = DiagramEdge(id: "\(parent)->\(id)", from: parent, to: id, endMarker: .none)
            e.span = line.span
            edges.append(e)
            if i == 1 { info.mergeEdges.insert(e.id) }
        }
        heads[current] = id
        return id
    }

    private mutating func commit(_ line: SourceLine, type: GitInfo.CommitType) {
        addCommit(line, type: type, parents: heads[current].map { [$0] } ?? [], attrs: attributes(line))
    }

    private mutating func addBranch(_ name: String, order: Double?, line: SourceLine?, nameRange: NSRange?) {
        created[name] = info.branches.count
        var b = GitInfo.Branch(name: name, order: order)
        var node = DiagramNode(id: b.id, kind: .gitBranch, title: name)
        node.titleIsIdentifier = false
        if let line {
            b.mentions = [line.span]
            node.declarationSpan = line.span
            node.declarationIsStandalone = true
            node.referenceSpans = [line.span]
            if let nameRange { b.nameSpans = [line.span(nameRange)]; node.titleSpan = line.span(nameRange) }
        }
        info.branches.append(b)
        nodes.append(node)
    }

    private mutating func mention(_ name: String, _ line: SourceLine, _ range: NSRange) {
        guard let i = info.branches.firstIndex(where: { $0.name == name }) else { return }
        info.branches[i].mentions.append(line.span)
        info.branches[i].nameSpans.append(line.span(range))
        if let n = nodes.firstIndex(where: { $0.id == "branch:" + name }) { nodes[n].referenceSpans.append(line.span) }
    }

    private mutating func branch(_ line: SourceLine) {
        guard let (name, range) = name(line, after: "branch") else {
            diagnostics.append(Diagnostic(line: line.number, message: "A branch needs a name: branch develop"))
            return
        }
        if created[name] != nil {
            diagnostics.append(Diagnostic(line: line.number, message: "Branch '\(name)' already exists; use checkout \(name).", severity: .error))
            return
        }
        let order = attributes(line)["order"].flatMap { Double($0.value) }
        addBranch(name, order: order, line: line, nameRange: range)
        // A new branch starts at the commit it was created from.
        heads[name] = heads[current]
        current = name
    }

    private mutating func checkout(_ line: SourceLine) {
        let word = line.trimmed.hasPrefix("switch") ? "switch" : "checkout"
        guard let (name, range) = name(line, after: word) else {
            diagnostics.append(Diagnostic(line: line.number, message: "\(word) needs a branch name."))
            return
        }
        guard created[name] != nil else {
            diagnostics.append(Diagnostic(line: line.number, message: "There is no branch '\(name)' to check out. Create it with branch \(name).", severity: .error))
            return
        }
        mention(name, line, range)
        current = name
    }

    private mutating func merge(_ line: SourceLine) {
        guard let (name, range) = name(line, after: "merge") else {
            diagnostics.append(Diagnostic(line: line.number, message: "merge needs a branch name."))
            return
        }
        guard created[name] != nil else {
            diagnostics.append(Diagnostic(line: line.number, message: "There is no branch '\(name)' to merge.", severity: .error))
            return
        }
        if name == current {
            diagnostics.append(Diagnostic(line: line.number, message: "A branch can't be merged into itself.", severity: .error))
            return
        }
        mention(name, line, range)
        // Mermaid refuses these merges.
        guard heads[current] != nil else {
            diagnostics.append(Diagnostic(line: line.number, message: "'\(current)' has no commits to merge into.", severity: .error))
            return
        }
        guard heads[name] != nil else {
            diagnostics.append(Diagnostic(line: line.number, message: "'\(name)' has no commits to merge.", severity: .error))
            return
        }
        if heads[current] == heads[name] {
            diagnostics.append(Diagnostic(line: line.number, message: "'\(name)' and '\(current)' are at the same commit: there is nothing to merge.", severity: .error))
            return
        }
        let parents = [heads[current], heads[name]].compactMap { $0 }
        addCommit(line, type: .merge, parents: parents, attrs: attributes(line))
    }

    private mutating func cherryPick(_ line: SourceLine) {
        let attrs = attributes(line)
        guard let source = attrs["id"]?.value, nodes.contains(where: { $0.id == source }) else {
            diagnostics.append(Diagnostic(line: line.number, message: "cherry-pick needs the id of an existing commit: cherry-pick id: \"A\"", severity: .error))
            return
        }
        var rest = attrs
        rest["id"] = nil
        let id = addCommit(line, type: .cherryPick, parents: heads[current].map { [$0] } ?? [], attrs: rest)
        var e = DiagramEdge(id: "\(source)->\(id)", from: source, to: id, line: .dotted, endMarker: .arrow)
        e.span = line.span
        edges.append(e)
        info.cherryPickEdges.insert(e.id)
    }
}
