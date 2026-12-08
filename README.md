<div align="center">

<img src="docs/media/icon.png" width="128" alt="Drawer icon">

# Drawer

**Sketch your architecture. Get real PlantUML and Mermaid.**

C4, UML class, ER, sequence, activity, flow, git and freeform diagrams for the Mac and iPad, where the spec and the drawing are the same thing —
edit either one and the other follows.

[![Download](https://img.shields.io/github/v/release/romadinov/drawer?label=download&color=2D5BFF)](https://github.com/romadinov/drawer/releases/latest)
![macOS 27](https://img.shields.io/badge/macOS-27-111?logo=apple)
![iPadOS 27](https://img.shields.io/badge/iPadOS-27-111?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)

<img src="docs/media/mac-demo.gif" width="800" alt="Drawer on the Mac: a C4 example, selecting and dragging an element, typing in the spec with completion, sketching a box that becomes a container, a voice command, converting to Mermaid and auto layout">

**▶ Narrated demos: [Mac (1:04)](https://github.com/romadinov/drawer/releases/download/v0.3.0/Drawer-mac-demo.mp4) · [iPad (1:40)](https://github.com/romadinov/drawer/releases/download/v0.3.0/Drawer-demo.mp4)**

</div>

---

## Why Drawer

Diagram tools make you choose: draw boxes by hand and lose the text, or write PlantUML and fight the layout.
Drawer keeps **both**. The spec is the source of truth for *what* is in the diagram; the drawing owns *where* things
are and how they look. Type in the spec and the canvas updates. Drag, sketch or rename on the canvas and Drawer
edits the spec for you — surgically, keeping your formatting and comments.

## Sketch it

Draw with Apple Pencil, a finger, a mouse or a trackpad.

- **Shapes become elements.** Boxes, circles, diamonds and stick figures turn into the right element for the diagram:
  containers and people in C4, classes in UML, entities in ER, participants in sequence diagrams; in activity
  diagrams a small circle is the start, a circle in a circle the end, a long thin box a fork bar.
- **It asks when it isn't sure.** A box could be a container, a system or a database — Drawer asks right next to the
  shape, then goes straight to naming it.
- **Handwriting becomes titles and labels.** Write inside a shape to name it, beside an arrow to label it.
- **Lines become relationships.** Draw from one element to another; in sequence diagrams the message lands at the
  height you drew it.
- **Sequence diagrams the way you draw them on paper.** Boxes (or stick figures) in a row with lines hanging under
  them are participants and lifelines, solid or dashed; arrows across are messages, in order from top to bottom.
  On a blank page that sketch becomes a sequence diagram.
- **Nesting by drawing.** Draw around elements to group them (C4 boundary, subgraph, package); draw inside a
  container to put components in it.
- **Nothing is lost.** Anything that isn't recognised stays as ink.

## Write it

- **PlantUML and Mermaid**, side by side with the canvas, convertible either way.
- **Autocompletion** for keywords, element names and arrows — the right ones for the diagram type.
- **Selections sync both ways**: click an element to find its line, put the caret on a line to select the element.

## Editable images, like draw.io

PNG and SVG exports carry the editable diagram inside them. Put `architecture.svg` in your README, open it in Drawer
later, change it, and it saves back to the same file.

<table>
<tr>
<td width="44%"><img src="docs/media/c4-container.svg" alt="C4 container diagram"></td>
<td width="28%"><img src="docs/media/uml-class.svg" alt="UML class diagram"></td>
<td width="28%"><img src="docs/media/sequence.svg" alt="Sequence diagram"></td>
</tr>
<tr>
<td align="center"><sub>C4 container (PlantUML)</sub></td>
<td align="center"><sub>UML class (PlantUML)</sub></td>
<td align="center"><sub>Sequence (PlantUML)</sub></td>
</tr>
</table>

<sub>These three SVGs were exported by Drawer — open any of them in Drawer to keep editing.</sub>

## Excalidraw in, Excalidraw out

- **Open `.excalidraw` files**, and PNGs or SVGs exported from Excalidraw with *Embed scene*. Boxes, ellipses and
  diamonds become elements, text inside them names them, arrows between them become relationships, frames and shapes
  drawn around others become groups, colours are kept and freehand lines stay as ink.
- **Paste from Excalidraw.** Copy shapes in Excalidraw and paste them into any diagram: they become elements *of that
  diagram* — a sketch pasted into a C4 diagram turns into containers.
- **Export or copy to Excalidraw.** *Export Excalidraw…* and *Copy for Excalidraw* draw the diagram in Excalidraw's
  hand-drawn style, with labels bound to their shapes and arrows bound to their ends, so it keeps working when you
  move things in Excalidraw. A `.excalidraw` file saved by Drawer also opens in Drawer exactly as it was.

## On the iPad

<img align="right" src="docs/media/demo.gif" width="300" alt="Sketching a C4 diagram on iPad: boxes become a software system and a database, a line becomes a relationship, and the spec updates as you type">

The companion app opens the same `.drawer` files from Files and iCloud Drive.

- **Apple Pencil first** — the Pencil always draws, fingers select and pan; an eraser, and Pencil double-tap to switch tools.
- **Floating tool palette** with an Add palette per diagram type.
- **Spec side by side**, with suggestions above the keyboard.
- **Share** diagrams as editable PNG or SVG.

<br clear="right">

## And more

- **Voice commands** — "add a database called orders", "connect web app to orders labelled reads",
  "API calls payments", "make orders a queue", "undo", "auto layout".
- **Copy and paste** — ⌘C puts the selection on the clipboard as PNG, SVG and PDF *and* as a diagram; paste a
  diagram (or an image exported by Drawer) into another and it merges, converting between PlantUML and Mermaid.
- **Auto layout** that respects groups and routes around obstacles, plus manual waypoints, routing styles,
  colours and free-form annotations that live only in the drawing.
- **Sequence diagrams** with activations, `alt`/`loop`/`opt`/`par` fragments, notes, dividers and autonumbering;
  drag a lifeline sideways or a message up and down.
- **Freeform diagrams** for anything ad hoc — a Git branching model, a quick sketch: every shape stays the shape
  you drew at the size you drew it, lines join them, nothing asks what it is or what to call it. It's still a
  Mermaid flowchart (or PlantUML rectangles and circles) underneath, marked with a `freeform` comment. There's a
  Git branching example to start from. Lines and text can be added from the palette too; lines that are nearly
  level or upright snap to exactly horizontal or vertical (drag either end to stretch them).
- **Git graphs** in Mermaid's `gitGraph` syntax — `commit`, `branch`, `checkout`, `merge`, `cherry-pick`, tags,
  `HIGHLIGHT`/`REVERSE` commits and `LR`/`TB`/`BT` — drawn on coloured branch lanes like Mermaid draws them. Add a
  commit by placing (or drawing) a circle on a branch's lane, a branch with a box; connect any commit to a commit on
  another branch to merge it right there in the history (or to a branch name to merge it now). Drag a commit along its lane
  to move it earlier or later, or onto another lane to make it on that branch; drag a branch name up or down to
  reorder the lanes (written as `order:` and `mainBranchOrder`, as Mermaid sorts them). Rename a branch and
  every `checkout` and `merge` follows. PlantUML has no git graph, so converting to
  PlantUML (or exporting to Excalidraw) keeps the same picture as a freeform drawing.
- **Activity diagrams** in PlantUML's `start` / `:action;` syntax with `if`/`switch`, `while`/`repeat`, `fork`/`split`,
  swimlanes, partitions and notes. Drawing and connecting steps rewrites the flow as structured PlantUML (a jump the
  syntax can't express goes through `(1)` connector circles); in Mermaid, activity diagrams are flowcharts with the
  start, stop and fork shapes.

## Install

**Mac:** download `Drawer-0.3.2.dmg` from the [latest release](https://github.com/romadinov/drawer/releases/latest),
open it and drag Drawer to Applications. Requires macOS 27 on Apple silicon. The app is signed but not notarized, so
the first time right-click it and choose **Open**.

**iPad / iPhone:** build from source (below) with your own signing team.

## Build from source

Requires Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
open Drawer.xcodeproj          # schemes: Drawer (macOS), DrawerMobile (iOS/iPadOS)

swift test --package-path Core # the diagram engine's test suite
```

For a device, set your team under **Signing & Capabilities** of the `DrawerMobile` target (or `DEVELOPMENT_TEAM` in
`project.yml`).

### Command line

The Mac app also works headless, which is handy for docs pipelines:

```bash
Drawer.app/Contents/MacOS/Drawer --export diagram.drawer diagram.svg   # or .png / .pdf; PNG and SVG stay editable
Drawer.app/Contents/MacOS/Drawer --export diagram.png  diagram.pdf     # inputs can be exported images too
Drawer.app/Contents/MacOS/Drawer --export sketch.excalidraw diagram.drawer   # Excalidraw in…
Drawer.app/Contents/MacOS/Drawer --export diagram.drawer diagram.excalidraw  # …and out
Drawer.app/Contents/MacOS/Drawer --ink sketch.drawer recognised.drawer # recognise ink in a file
```

## How it's built

| Folder | What's in it |
|---|---|
| `Core/` | **DrawerCore**, a Swift package with no UI: PlantUML and Mermaid parsers with source spans, the minimal-diff spec editor, layout and geometry, ink recognition, voice commands, completion, embedding diagrams in PNG/SVG, and Excalidraw import/export. |
| `Shared/` | The renderer (Core Graphics, with an SVG back end), the document, handwriting reading (Vision) and speech — used by both apps. |
| `App/` | The macOS app (AppKit canvas, spec editor, inspector). |
| `Mobile/` | The iPad/iPhone app and its UI tests, including the script that records the demo above. |

Both demo videos are reproducible. On iPad, `Mobile/UITests/DemoTests.swift` drives the app scene by scene, timed to
the narration in `docs/demo/narration.json`, and `docs/demo/record.sh` records it. On the Mac, a debug build run with
`--record-demo DIR` plays `App/Sources/MacDemo.swift`, timed to `docs/demo/mac-narration.json`, and records its own
windows frame by frame.
