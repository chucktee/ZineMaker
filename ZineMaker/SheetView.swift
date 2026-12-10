import SwiftUI

enum RenderMode: Equatable {
    case edit(guides: Bool)
    case print

    var editing: Bool { self != .print }
}

/// The sheet exactly as it prints: one slot per pair of facing pages, alternate rows rotated 180°.
/// Laid out in real points; the canvas scales it to fit the window.
struct SheetView: View {
    @Binding var zine: ZineData
    @Binding var selection: Selection
    let mode: RenderMode

    var body: some View {
        let size = zine.sheetSize
        let page = zine.pageSize
        ZStack(alignment: .topLeading) {
            Color.white
            let placements = Imposition.placements(zine.format)
            ForEach(Array(placements.indices), id: \.self) { i in
                let place = placements[i]
                SlotView(slot: $zine.slots[i], index: i, pageSize: page,
                         selection: $selection, editing: mode.editing)
                    .rotationEffect(place.rotated ? .degrees(180) : .zero)
                    .offset(x: CGFloat(place.column) * page.width, y: CGFloat(place.row) * page.height)
            }
            switch mode {
            case .edit(let guides):
                if guides { GuidesView(size: size, format: zine.format, printing: false, showPrinterMargin: !zine.trim) }
            case .print:
                if zine.printGuides { GuidesView(size: size, format: zine.format, printing: true) }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }
}

/// The whole piece of paper. Without trimming that is just the sheet; with trimming the
/// sheet sits inside the paper with trim lines around it.
struct PaperView: View {
    @Binding var zine: ZineData
    @Binding var selection: Selection
    let mode: RenderMode

    var body: some View {
        let paper = zine.paperSheet
        let inset = zine.trimInset
        ZStack {
            Color.white
            SheetView(zine: $zine, selection: $selection, mode: mode)
            if zine.trim {
                TrimMarks(paper: paper, inset: inset, printing: mode == .print)
            }
        }
        .frame(width: paper.width, height: paper.height)
        .clipped()
    }
}

/// A fine line to cut along, plus corner marks in the waste strip. On screen the waste
/// strip is hatched grey so it is obvious it will not be part of the zine.
private struct TrimMarks: View {
    let paper: CGSize
    let inset: CGFloat
    let printing: Bool

    var body: some View {
        let rect = CGRect(origin: .zero, size: paper).insetBy(dx: inset, dy: inset)
        ZStack(alignment: .topLeading) {
            if !printing {
                Path { p in
                    p.addRect(CGRect(origin: .zero, size: paper))
                    p.addRect(rect)
                }
                .fill(Color.gray.opacity(0.35), style: FillStyle(eoFill: true))
            }
            Path { p in p.addRect(rect) }
                .stroke(printing ? Color.black.opacity(0.5) : Color.orange,
                        style: StrokeStyle(lineWidth: printing ? 0.3 : 1))
            // Corner marks, running outward from each corner toward the paper edge.
            Path { p in
                for x in [rect.minX, rect.maxX] {
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: inset - 1))
                    p.move(to: CGPoint(x: x, y: paper.height)); p.addLine(to: CGPoint(x: x, y: paper.height - inset + 1))
                }
                for y in [rect.minY, rect.maxY] {
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: inset - 1, y: y))
                    p.move(to: CGPoint(x: paper.width, y: y)); p.addLine(to: CGPoint(x: paper.width - inset + 1, y: y))
                }
            }
            .stroke(Color.black.opacity(printing ? 0.6 : 0.4), lineWidth: 0.3)
        }
        .frame(width: paper.width, height: paper.height)
        .allowsHitTesting(false)
    }
}

/// The same slots, upright and in reading order, for comfortable editing.
struct ReadingView: View {
    @Binding var zine: ZineData
    @Binding var selection: Selection

    private static let spacing: CGFloat = 28
    private static let captionHeight: CGFloat = 16

    private static func columns(_ format: ZineFormat) -> Int { format == .eight ? 2 : 4 }

    static func size(for zine: ZineData) -> CGSize {
        let p = zine.pageSize
        let cols = columns(zine.format)
        let rows = zine.format.slotCount / cols
        return CGSize(width: (p.width * 2) * CGFloat(cols) + spacing * CGFloat(cols - 1),
                      height: (p.height + captionHeight) * CGFloat(rows) + spacing * CGFloat(rows - 1))
    }

    var body: some View {
        let cols = Self.columns(zine.format)
        let rows = zine.format.slotCount / cols
        VStack(spacing: Self.spacing) {
            ForEach(Array(0..<rows), id: \.self) { r in
                HStack(spacing: Self.spacing) {
                    ForEach(Array(0..<cols), id: \.self) { c in
                        item(r * cols + c)
                    }
                }
            }
        }
    }

    private func caption(_ i: Int) -> String {
        let place = Imposition.pages(slot: i)
        if i == 0 { return "Outside — back cover (left) · front cover (right)" }
        return "Pages \(Imposition.shortName(place.left))–\(Imposition.shortName(place.right))"
    }

    private func item(_ i: Int) -> some View {
        let page = zine.pageSize
        return VStack(spacing: 0) {
            Text(caption(i))
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(height: Self.captionHeight, alignment: .top)
            SlotView(slot: $zine.slots[i], index: i, pageSize: page,
                     selection: $selection, editing: true)
                .background(Color.white.shadow(color: .black.opacity(0.3), radius: 4, y: 1))
                .overlay {
                    // The fold between the two pages.
                    Path { p in
                        p.move(to: CGPoint(x: page.width, y: 0))
                        p.addLine(to: CGPoint(x: page.width, y: page.height))
                    }
                    .stroke(Color.blue.opacity(0.6), style: StrokeStyle(lineWidth: 0.75, dash: [4, 3]))
                    .allowsHitTesting(false)
                }
        }
    }
}

struct SlotView: View {
    @Binding var slot: Slot
    let index: Int
    let pageSize: CGSize
    @Binding var selection: Selection
    let editing: Bool

    var body: some View {
        Group {
            if slot.merged {
                PanelView(panel: $slot.wide, ref: PanelRef(slot: index, part: .wide),
                          size: CGSize(width: pageSize.width * 2, height: pageSize.height),
                          selection: $selection, editing: editing)
            } else {
                HStack(spacing: 0) {
                    PanelView(panel: $slot.left, ref: PanelRef(slot: index, part: .left),
                              size: pageSize, selection: $selection, editing: editing)
                    PanelView(panel: $slot.right, ref: PanelRef(slot: index, part: .right),
                              size: pageSize, selection: $selection, editing: editing)
                }
            }
        }
        .frame(width: pageSize.width * 2, height: pageSize.height)
    }
}

/// Fold and cut marks. On screen: dashed fold lines, red cut lines and the typical printer
/// margin. On paper: small tick marks where the folds meet the edge and fine dashed cut lines.
struct GuidesView: View {
    let size: CGSize
    let format: ZineFormat
    let printing: Bool
    var showPrinterMargin = true

    private var cell: CGSize {
        CGSize(width: size.width / CGFloat(format.columns), height: size.height / CGFloat(format.rows))
    }

    private func point(_ x: Int, _ y: Int) -> CGPoint {
        CGPoint(x: CGFloat(x) * cell.width, y: CGFloat(y) * cell.height)
    }

    private func path(_ segments: [GridSegment]) -> Path {
        Path { p in
            for s in segments {
                p.move(to: point(s.x0, s.y0))
                p.addLine(to: point(s.x1, s.y1))
            }
        }
    }

    var body: some View {
        let guides = Imposition.guides(format)
        ZStack(alignment: .topLeading) {
            if printing {
                // Every grid line gets creased, so mark where each one meets the sheet edge.
                Path { p in
                    for i in 1..<format.columns {
                        let x = cell.width * CGFloat(i)
                        p.move(to: CGPoint(x: x, y: 18)); p.addLine(to: CGPoint(x: x, y: 28))
                        p.move(to: CGPoint(x: x, y: size.height - 28)); p.addLine(to: CGPoint(x: x, y: size.height - 18))
                    }
                    for j in 1..<format.rows {
                        let y = cell.height * CGFloat(j)
                        p.move(to: CGPoint(x: 18, y: y)); p.addLine(to: CGPoint(x: 28, y: y))
                        p.move(to: CGPoint(x: size.width - 28, y: y)); p.addLine(to: CGPoint(x: size.width - 18, y: y))
                    }
                }
                .stroke(Color.black.opacity(0.45), lineWidth: 0.3)

                path(guides.cuts)
                    .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 0.3, dash: [2, 2]))
            } else {
                path(guides.folds)
                    .stroke(Color.blue.opacity(0.65), style: StrokeStyle(lineWidth: 0.75, dash: [4, 3]))

                if showPrinterMargin {
                    Rectangle()
                        .inset(by: 18)
                        .stroke(Color.gray.opacity(0.6), style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                }

                path(guides.cuts)
                    .stroke(Color.red, lineWidth: 1.25)

                ForEach(Array(guides.cuts.enumerated()), id: \.offset) { _, s in
                    let a = point(s.x0, s.y0), b = point(s.x1, s.y1)
                    HStack(spacing: 2) {
                        Image(systemName: "scissors")
                        Text("CUT")
                    }
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.red))
                    .position(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}
