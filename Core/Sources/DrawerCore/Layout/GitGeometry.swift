import Foundation

/// Lays out a git graph the way Mermaid does: one lane per branch, commits in time order along the lanes.
/// Positions come from the text alone (dragging a commit doesn't move it).
public struct GitGeometry: Sendable {
    public struct Lane: Sendable, Equatable {
        public var name: String
        public var index: Int
        public var start: Point
        public var end: Point
        /// The branch name pill.
        public var label: Rect
    }

    public static let laneGap = 60.0
    public static let commitGap = 52.0
    public static let radius = 10.0
    /// Branch colours by lane (they repeat after eight).
    public static let colors = ["#2F6FDE", "#2EA44F", "#D9822B", "#8E44AD", "#D6336C", "#0FA3B1", "#B8860B", "#5C6B7A"]
    public static func color(lane: Int) -> String { colors[lane % colors.count] }

    public private(set) var lanes: [Lane] = []
    public private(set) var commits: [String: Point] = [:]
    public private(set) var paths: [String: [Point]] = [:]
    public private(set) var frames: [String: Rect] = [:]
    /// Where the commit ids go.
    public private(set) var labels: [Rect] = []
    public let orientation: Direction
    /// Distance between neighbouring lanes.
    public private(set) var laneSpacing = GitGeometry.laneGap

    public init(parsed: ParsedDiagram, measure: TextMeasurer) {
        let git = parsed.git ?? GitInfo()
        orientation = git.orientation
        let vertical = orientation != .leftRight
        let labelSizes = git.branches.map { b -> Size in
            let t = measure(b.name, .title, nil)
            return Size(width: (t.width + 18).rounded(.up), height: (t.height + 8).rounded(.up))
        }
        let widest = labelSizes.map(\.width).max() ?? 60
        let tallest = labelSizes.map(\.height).max() ?? 22
        // Where the first commit sits along the lanes (after the branch names).
        let first = vertical ? tallest + 34 : widest + 34
        let length = first + Double(max(git.commits.count, 1)) * Self.commitGap
        laneSpacing = vertical ? max(Self.laneGap, widest + 16) : Self.laneGap
        let spacing = laneSpacing
        func point(lane: Int, step: Int) -> Point {
            let along = first + Double(step) * Self.commitGap
            let across = Double(lane) * spacing
            switch orientation {
            case .topDown: return Point(x: across, y: along)
            case .bottomUp: return Point(x: across, y: length + first - along)
            default: return Point(x: along, y: across)
            }
        }
        for (i, b) in git.branches.enumerated() {
            let s = labelSizes[i]
            let origin = point(lane: i, step: 0)
            let label: Rect
            let start: Point, end: Point
            switch orientation {
            case .topDown:
                label = Rect(x: origin.x - s.width / 2, y: 0, width: s.width, height: s.height)
                start = Point(x: origin.x, y: s.height + 6); end = Point(x: origin.x, y: length)
            case .bottomUp:
                label = Rect(x: origin.x - s.width / 2, y: length + first - 0 + 8, width: s.width, height: s.height)
                start = Point(x: origin.x, y: length + first); end = Point(x: origin.x, y: first - 6)
            default:
                label = Rect(x: widest - s.width, y: origin.y - s.height / 2, width: s.width, height: s.height)
                start = Point(x: widest + 6, y: origin.y); end = Point(x: length, y: origin.y)
            }
            lanes.append(Lane(name: b.name, index: i, start: start, end: end, label: label))
            frames[b.id] = label
        }
        let r = Self.radius
        for (step, c) in git.commits.enumerated() {
            let p = point(lane: git.branchIndex(c.branch), step: step)
            commits[c.id] = p
            frames[c.id] = Rect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
            // Room for the commit's id (beside it, below it, or slanted when it's wider than the gap).
            let title = parsed.node(c.id)?.title ?? ""
            if !title.isEmpty {
                let t = measure(title, .caption, nil)
                if vertical {
                    labels.append(Rect(x: p.x + r, y: p.y - t.height / 2, width: t.width + 12, height: t.height))
                } else if t.width <= Self.commitGap - 6 {
                    labels.append(Rect(x: p.x - t.width / 2, y: p.y + r, width: t.width, height: t.height + 5))
                } else {
                    labels.append(Rect(x: p.x, y: p.y + r, width: t.width * 0.81 + 4, height: t.width * 0.59 + t.height + 6))
                }
            }
        }
        for e in parsed.edges {
            guard let a = commits[e.from], let b = commits[e.to] else { continue }
            var pts: [Point]
            if git.cherryPickEdges.contains(e.id) || a.x == b.x || a.y == b.y {
                pts = [a, b]
            } else if git.mergeEdges.contains(e.id) {
                // Along the merged branch's lane, then across into the merge commit (as Mermaid draws it).
                pts = vertical ? [a, Point(x: a.x, y: b.y), b] : [a, Point(x: b.x, y: a.y), b]
            } else {
                // Branching off: across from the parent to the new lane, then along it.
                pts = vertical ? [a, Point(x: b.x, y: a.y), b] : [a, Point(x: a.x, y: b.y), b]
            }
            paths[e.id] = Self.clipped(pts, radius: r)
        }
    }

    /// The lane slot nearest to `point` (across the lanes).
    public func laneIndex(near point: Point) -> Int? {
        guard !lanes.isEmpty else { return nil }
        let across = orientation == .leftRight ? point.y : point.x
        let first = orientation == .leftRight ? lanes[0].start.y : lanes[0].start.x
        return min(max(Int(((across - first) / laneSpacing).rounded()), 0), lanes.count - 1)
    }

    public var bounds: Rect? {
        var all = lanes.map(\.label)
        for l in lanes { all.append(Rect(x: min(l.start.x, l.end.x), y: min(l.start.y, l.end.y), width: abs(l.end.x - l.start.x) + 1, height: abs(l.end.y - l.start.y) + 1)) }
        all += frames.values
        all += labels
        guard let f = all.first else { return nil }
        return all.dropFirst().reduce(f) { $0.union($1) }
    }

    /// Ends start and stop at the commit circles, not their centres.
    static func clipped(_ pts: [Point], radius r: Double) -> [Point] {
        guard pts.count >= 2 else { return pts }
        var p = pts
        func toward(_ a: Point, _ b: Point) -> Point {
            let d = hypot(b.x - a.x, b.y - a.y)
            guard d > r else { return a }
            return Point(x: a.x + (b.x - a.x) / d * r, y: a.y + (b.y - a.y) / d * r)
        }
        p[0] = toward(pts[0], pts[1])
        p[p.count - 1] = toward(pts[pts.count - 1], pts[pts.count - 2])
        return p
    }
}
