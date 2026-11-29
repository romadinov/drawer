import Testing
@testable import DrawerCore

/// Sequence diagrams drawn the way people draw them on paper: boxes, lines hanging under them, arrows across.
struct SequenceSketchTests {
    func dashes(x: Double, from top: Double, to bottom: Double) -> [InkItem] {
        stride(from: top, to: bottom, by: 24).map { y in
            .text(nil, bounds: Rect(x: x - 2, y: y, width: 4, height: 12), strokes: [Pen.polyline([Point(x: x, y: y), Point(x: x, y: y + 12)])])
        }
    }

    @Test func blankSketchBecomesASequenceDiagram() {
        for language in SpecLanguage.allCases {
            var state = DrawingState(language: language, spec: DiagramStarter.blankSpec(.flowchart, language: language))
            let items: [InkItem] = [
                .shape(.rectangle, Rect(x: 0, y: 0, width: 120, height: 50)),
                .text("Client", bounds: Rect(x: 30, y: 15, width: 60, height: 20), strokes: []),
                .shape(.rectangle, Rect(x: 300, y: 0, width: 120, height: 50)),
                .text("Server", bounds: Rect(x: 330, y: 15, width: 60, height: 20), strokes: []),
                .connector(from: Point(x: 62, y: 55), to: Point(x: 58, y: 400), headAtStart: false, headAtEnd: false),
            ] + dashes(x: 361, from: 56, to: 400) + [
                // Drawn bottom first: the reply, then the request above it.
                .connector(from: Point(x: 358, y: 260), to: Point(x: 62, y: 262), headAtStart: false, headAtEnd: true),
                .text("token", bounds: Rect(x: 180, y: 232, width: 50, height: 18), strokes: []),
                .connector(from: Point(x: 60, y: 150), to: Point(x: 360, y: 152), headAtStart: false, headAtEnd: true),
                .text("login", bounds: Rect(x: 180, y: 122, width: 50, height: 18), strokes: []),
            ]
            InkCommit.apply(items, to: &state)
            let p = SpecParser.parse(state.spec, language: language)
            #expect(p.family == .sequence, "\(language): \(state.spec)")
            #expect(p.nodes.map(\.title) == ["Client", "Server"], "\(language): \(state.spec)")
            #expect(p.edges.map { "\($0.from)>\($0.to):\($0.label ?? "")" } == ["Client>Server:login", "Server>Client:token"], "\(language): \(state.spec)")
            #expect(state.decorations.isEmpty, "\(language): lifelines are drawn by Drawer, not kept as ink: \(state.decorations.map(\.kind))")
        }
    }

    @Test func drawingOntoASequenceDiagram() {
        var state = DrawingState(language: .plantUML, spec: "@startuml\nhide footbox\nparticipant A\n@enduml\n")
        let parsed = Engine.reconcile(&state)
        let a = DiagramGeometry(parsed: parsed, state: state).frames["A"]!
        // A second participant with its own lifeline, and an arrow far below anything there yet.
        InkCommit.apply([
            .shape(.rectangle, Rect(x: a.maxX + 150, y: a.minY, width: 110, height: 44)),
            .text("B", bounds: Rect(x: a.maxX + 200, y: a.minY + 12, width: 12, height: 20), strokes: []),
            .connector(from: Point(x: a.maxX + 205, y: a.maxY + 4), to: Point(x: a.maxX + 207, y: a.maxY + 500), headAtStart: false, headAtEnd: false),
            .connector(from: Point(x: a.midX, y: a.maxY + 420), to: Point(x: a.maxX + 205, y: a.maxY + 424), headAtStart: false, headAtEnd: true),
        ], to: &state)
        let p = SpecParser.parse(state.spec, language: .plantUML)
        #expect(p.family == .sequence)
        #expect(p.edges.map { "\($0.from)>\($0.to)" } == ["A>B"], "\(state.spec)")
        #expect(state.decorations.isEmpty, "\(state.decorations.map(\.kind))")
    }

    @Test func verticalArrowsInAFlowchartStillConnect() {
        var state = DrawingState(language: .mermaid, spec: "flowchart TD\n")
        InkCommit.apply([
            .shape(.rectangle, Rect(x: 0, y: 0, width: 120, height: 50)),
            .shape(.rectangle, Rect(x: 0, y: 200, width: 120, height: 50)),
            .connector(from: Point(x: 60, y: 55), to: Point(x: 60, y: 195), headAtStart: false, headAtEnd: false),
        ], to: &state)
        let p = SpecParser.parse(state.spec, language: .mermaid)
        #expect(p.family == .flowchart)
        #expect(p.edges.count == 1, "\(state.spec)")
    }

    @Test func penStrokesThroughTheRecogniser() {
        func box(_ r: Rect) -> InkStroke {
            Pen.polyline([Point(x: r.minX, y: r.minY), Point(x: r.maxX, y: r.minY), Point(x: r.maxX, y: r.maxY), Point(x: r.minX, y: r.maxY), Point(x: r.minX, y: r.minY + 2)])
        }
        func arrow(_ a: Point, _ b: Point) -> [InkStroke] {
            let d = b.x > a.x ? -1.0 : 1.0
            return [Pen.polyline([a, b]), Pen.polyline([Point(x: b.x + 14 * d, y: b.y - 9), b, Point(x: b.x + 14 * d, y: b.y + 9)])]
        }
        var strokes = [box(Rect(x: 0, y: 0, width: 120, height: 50)), box(Rect(x: 300, y: 0, width: 120, height: 50)),
                       Pen.polyline([Point(x: 60, y: 54), Point(x: 61, y: 420)])]
        for y in stride(from: 56.0, to: 420, by: 26) { strokes.append(Pen.polyline([Point(x: 360, y: y), Point(x: 360.5, y: y + 13)])) }
        strokes += arrow(Point(x: 64, y: 150), Point(x: 356, y: 150)) + arrow(Point(x: 356, y: 260), Point(x: 64, y: 260))
        let items = InkRecognizer.recognize(strokes)
        var state = DrawingState(language: .plantUML, spec: DiagramStarter.blankSpec(.flowchart, language: .plantUML))
        InkCommit.apply(items, to: &state)
        let p = SpecParser.parse(state.spec, language: .plantUML)
        #expect(p.family == .sequence, "\(items)\n\(state.spec)")
        #expect(p.nodes.count == 2, "\(state.spec)")
        #expect(p.edges.count == 2, "\(items)\n\(state.spec)")
        #expect(state.decorations.isEmpty, "\(state.decorations.map(\.kind))")
    }
}
