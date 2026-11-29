import Testing
@testable import DrawerCore

/// Ad hoc drawings: shapes stay what was drawn, at the size drawn, with nothing to choose or name.
struct FreeformTests {
    @Test func gitSketch() {
        for language in SpecLanguage.allCases {
            var state = DrawingState(language: language, spec: DiagramStarter.blankSpec(.freeform, language: language))
            let result = InkCommit.apply([
                .shape(.ellipse, Rect(x: 100, y: 40, width: 24, height: 24)),
                .shape(.ellipse, Rect(x: 220, y: 40, width: 24, height: 24)),
                .shape(.ellipse, Rect(x: 160, y: 120, width: 24, height: 24)),
                .connector(from: Point(x: 128, y: 52), to: Point(x: 216, y: 52), headAtStart: false, headAtEnd: false),
                .connector(from: Point(x: 120, y: 62), to: Point(x: 164, y: 122), headAtStart: false, headAtEnd: true),
                .text("main", bounds: Rect(x: 20, y: 44, width: 40, height: 18), strokes: []),
                .shape(.diamond, Rect(x: 300, y: 100, width: 80, height: 60)),
                .shape(.rectangle, Rect(x: 300, y: 200, width: 200, height: 40)),
                .text("Release", bounds: Rect(x: 360, y: 210, width: 70, height: 18), strokes: []),
            ], to: &state)
            let p = SpecParser.parse(state.spec, language: language)
            #expect(p.family == .freeform, "\(language): \(state.spec)")
            #expect(p.diagnostics.isEmpty, "\(language): \(p.diagnostics)")
            let circles = p.nodes.filter { $0.kind == .circle }
            #expect(circles.count == 3, "\(language): \(state.spec)")
            #expect(circles.allSatisfy { $0.title.trimmingCharacters(in: .whitespaces).isEmpty && state.layout[$0.id]?.size == Size(width: 24, height: 24) },
                    "\(language): commits stay small and blank")
            #expect(p.edges.count == 2, "\(language): \(state.spec)")
            #expect(p.edges.contains { $0.endMarker == .none }, "a line without a head stays a line")
            #expect(p.nodes.contains { $0.kind == .box && $0.title == "Release" && state.layout[$0.id]?.size?.width == 200 })
            // Mermaid has a diamond node; PlantUML keeps it as a drawn diamond.
            #expect(language == .mermaid ? p.nodes.contains { $0.kind == .diamond } : state.decorations.contains { $0.kind == .diamond })
            #expect(state.decorations.contains { $0.kind == .text && $0.text == "main" })
            #expect(result.choices.isEmpty && result.untitled.isEmpty, "nothing to choose or name")
        }
    }

    @Test func exampleKeepsItsDrawing() {
        let t = DiagramTemplate.all.first { $0.name == "Git Branching" }!
        var state = DiagramTemplate.initialState(spec: t.spec, language: t.language)
        let parsed = Engine.reconcile(&state)
        #expect(parsed.family == .freeform)
        #expect(state.layout["M3"]?.position == Point(x: 660, y: 40))
        #expect(state.styles["edge:F2->D3"]?.stroke == "#E8A600")
        // Converting keeps the freeform marker.
        Engine.convert(&state, to: .plantUML, parsed: parsed)
        let p = SpecParser.parse(state.spec, language: .plantUML)
        #expect(p.family == .freeform, "\(state.spec)")
        #expect(p.edges.filter { $0.line == .invisible }.count == 3, "branch labels stay unlinked: \(state.spec)")
    }

    @Test func linesStraighten() {
        #expect(Decoration.straightened(from: Point(x: 0, y: 0), to: Point(x: 200, y: 14)) == Point(x: 200, y: 0))
        #expect(Decoration.straightened(from: Point(x: 0, y: 0), to: Point(x: -10, y: -150)) == Point(x: 0, y: -150))
        #expect(Decoration.straightened(from: Point(x: 0, y: 0), to: Point(x: 100, y: 80)) == Point(x: 100, y: 80))
        // A hand-drawn line away from any shape stays a line, made level.
        var state = DrawingState(language: .mermaid, spec: DiagramStarter.blankSpec(.freeform, language: .mermaid))
        Engine.reconcile(&state)
        InkCommit.apply([.connector(from: Point(x: 0, y: 300), to: Point(x: 400, y: 318), headAtStart: false, headAtEnd: false)], to: &state)
        #expect(state.decorations.count == 1)
        #expect(state.decorations.first?.kind == .line)
        #expect(state.decorations.first?.frame.size.height == 0)
    }
}
