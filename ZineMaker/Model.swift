import SwiftUI

// MARK: - Paper

/// A paper size, as the printer reports it (portrait or landscape — the zine always
/// uses it landscape).
struct PaperSize: Codable, Hashable, Identifiable {
    var name: String
    /// Points.
    var width: Double
    var height: Double
    /// The printer driver's identifier for this paper, when it came from a printer. Lets the
    /// print job pick the exact variant (for example a borderless one).
    var paperID: String?

    var id: String { "\(paperID ?? name)|\(Int(width.rounded()))x\(Int(height.rounded()))" }

    /// Landscape sheet size in points.
    var size: CGSize { CGSize(width: max(width, height), height: min(width, height)) }

    var label: String {
        let mm = 25.4 / 72
        return String(format: "%@ — %.0f × %.0f mm", name, min(width, height) * mm, max(width, height) * mm)
    }

    static let letter = PaperSize(name: "US Letter", width: 612, height: 792)
    static let a4 = PaperSize(name: "A4", width: 595.28, height: 841.89)

    /// Offered whatever printer is (or is not) installed.
    static let standard: [PaperSize] = [
        letter,
        PaperSize(name: "US Legal", width: 612, height: 1008),
        PaperSize(name: "Tabloid", width: 792, height: 1224),
        PaperSize(name: "A3", width: 841.89, height: 1190.55),
        a4,
        PaperSize(name: "A5", width: 419.53, height: 595.28),
    ]
}

extension PaperSize {
    /// Older documents stored just "letter" or "a4".
    init(from decoder: Decoder) throws {
        if let legacy = try? decoder.singleValueContainer().decode(String.self) {
            self = legacy == "a4" ? .a4 : .letter
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decode(String.self, forKey: .name),
                  width: try c.decode(Double.self, forKey: .width),
                  height: try c.decode(Double.self, forKey: .height),
                  paperID: try c.decodeIfPresent(String.self, forKey: .paperID))
    }
}

// MARK: - Imposition

enum ZineFormat: String, Codable, CaseIterable, Identifiable {
    case eight, sixteen

    var id: String { rawValue }
    var name: String { self == .eight ? "8 pages" : "16 pages" }
    var pageCount: Int { self == .eight ? 8 : 16 }
    /// Each slot is one pair of facing pages.
    var slotCount: Int { pageCount / 2 }
    var columns: Int { 4 }
    var rows: Int { self == .eight ? 2 : 4 }
    /// The 16-page sheet is a 4 x 4 grid, printed portrait so the pages stay upright.
    var portraitSheet: Bool { self == .sixteen }

    static let maxSlots = 8
}

/// A stretch of fold or cut line, in whole grid units (columns across, rows down).
struct GridSegment: Equatable {
    var x0: Int, y0: Int, x1: Int, y1: Int
}

/// Where each reader-facing spread lands on the printed sheet.
///
/// Slot 0 is the outside of the booklet (back cover on the left, front cover on the right);
/// slot n is the nth inside spread. Rows alternate between upright and rotated 180°:
///
///     8 pages, landscape            16 pages, portrait
///     (top row upside down)         (rows 1 and 3 upside down)
///
///      6 |  5 |  4 |  3              4 |  3 |  2 |  1
///      B |  F |  1 |  2              5 |  6 |  B |  F
///                                    8 |  7 | 14 | 13
///                                    9 | 10 | 11 | 12
///
/// In both, the pages form one ring of paper in reading order: every pair of pages the
/// reader sees side by side is also side by side on the sheet, so each pair can be either
/// two separate pages or one merged landscape spread. Every panel edge that is not part of
/// that ring gets cut; the rest are folds.
enum Imposition {
    struct SlotPlacement {
        let column: Int     // leftmost sheet column the slot occupies
        let row: Int
        let rotated: Bool   // printed upside down on the sheet
    }

    static func placements(_ format: ZineFormat) -> [SlotPlacement] {
        switch format {
        case .eight:
            return [
                SlotPlacement(column: 0, row: 1, rotated: false),
                SlotPlacement(column: 2, row: 1, rotated: false),
                SlotPlacement(column: 2, row: 0, rotated: true),
                SlotPlacement(column: 0, row: 0, rotated: true),
            ]
        case .sixteen:
            return [
                SlotPlacement(column: 2, row: 1, rotated: false),
                SlotPlacement(column: 2, row: 0, rotated: true),
                SlotPlacement(column: 0, row: 0, rotated: true),
                SlotPlacement(column: 0, row: 1, rotated: false),
                SlotPlacement(column: 0, row: 2, rotated: true),
                SlotPlacement(column: 0, row: 3, rotated: false),
                SlotPlacement(column: 2, row: 3, rotated: false),
                SlotPlacement(column: 2, row: 2, rotated: true),
            ]
        }
    }

    /// Page numbers for a slot: 0 = back cover, 1 = front cover, n = inside page n - 1.
    static func pages(slot: Int) -> (left: Int, right: Int) {
        slot == 0 ? (0, 1) : (slot * 2, slot * 2 + 1)
    }

    static func pageName(_ page: Int) -> String {
        switch page {
        case 0: return "Back cover"
        case 1: return "Front cover"
        default: return "Page \(page - 1)"
        }
    }

    static func shortName(_ page: Int) -> String {
        switch page {
        case 0: return "BACK"
        case 1: return "FRONT"
        default: return "\(page - 1)"
        }
    }

    /// Fold and cut lines, worked out from the page placement: neighbouring panels that are
    /// consecutive pages stay joined (a fold); all other shared edges are cut.
    static func guides(_ format: ZineFormat) -> (folds: [GridSegment], cuts: [GridSegment]) {
        let n = format.pageCount
        var grid = Array(repeating: Array(repeating: 0, count: format.columns), count: format.rows)
        for (i, place) in placements(format).enumerated() {
            let pair = pages(slot: i)
            // Position in the ring of pages: front cover first, back cover last.
            let left = pair.left == 0 ? n - 1 : pair.left - 1
            let right = pair.right - 1
            grid[place.row][place.column + (place.rotated ? 1 : 0)] = left
            grid[place.row][place.column + (place.rotated ? 0 : 1)] = right
        }
        func joined(_ a: Int, _ b: Int) -> Bool {
            let d = abs(a - b)
            return d == 1 || d == n - 1
        }
        var folds: [GridSegment] = [], cuts: [GridSegment] = []
        for r in 0..<format.rows {
            for c in 0..<format.columns {
                if c + 1 < format.columns {
                    let seg = GridSegment(x0: c + 1, y0: r, x1: c + 1, y1: r + 1)
                    if joined(grid[r][c], grid[r][c + 1]) { folds.append(seg) } else { cuts.append(seg) }
                }
                if r + 1 < format.rows {
                    let seg = GridSegment(x0: c, y0: r + 1, x1: c + 1, y1: r + 1)
                    if joined(grid[r][c], grid[r + 1][c]) { folds.append(seg) } else { cuts.append(seg) }
                }
            }
        }
        return (merged(folds), merged(cuts))
    }

    /// Joins end-to-end segments on the same line into single longer ones.
    private static func merged(_ segments: [GridSegment]) -> [GridSegment] {
        var result: [GridSegment] = []
        let horizontal = segments.filter { $0.y0 == $0.y1 }.sorted { ($0.y0, $0.x0) < ($1.y0, $1.x0) }
        let vertical = segments.filter { $0.x0 == $0.x1 }.sorted { ($0.x0, $0.y0) < ($1.x0, $1.y0) }
        for seg in horizontal {
            if let last = result.last, last.y0 == last.y1, last.y0 == seg.y0, last.x1 == seg.x0 {
                result[result.count - 1].x1 = seg.x1
            } else {
                result.append(seg)
            }
        }
        for seg in vertical {
            if let last = result.last, last.x0 == last.x1, last.x0 == seg.x0, last.y1 == seg.y0 {
                result[result.count - 1].y1 = seg.y1
            } else {
                result.append(seg)
            }
        }
        return result
    }
}

// MARK: - Content

struct RGBA: Codable, Equatable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double = 1

    static let white = RGBA(r: 1, g: 1, b: 1)
    static let black = RGBA(r: 0, g: 0, b: 0)

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}

extension RGBA {
    init(_ color: Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(r: Double(c.redComponent), g: Double(c.greenComponent),
                  b: Double(c.blueComponent), a: Double(c.alphaComponent))
    }
}

extension Binding where Value == RGBA {
    var asColor: Binding<Color> {
        Binding<Color>(get: { wrappedValue.color }, set: { wrappedValue = RGBA($0) })
    }
}

enum FontDesign: String, Codable, CaseIterable, Identifiable {
    case sans, serif, rounded, mono

    var id: String { rawValue }
    var name: String {
        switch self {
        case .sans: return "Sans"
        case .serif: return "Serif"
        case .rounded: return "Rounded"
        case .mono: return "Mono"
        }
    }
    var design: Font.Design {
        switch self {
        case .sans: return .default
        case .serif: return .serif
        case .rounded: return .rounded
        case .mono: return .monospaced
        }
    }
}

enum TextAlign: String, Codable, CaseIterable, Identifiable {
    case leading, center, trailing

    var id: String { rawValue }
    var alignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
    var symbol: String {
        switch self {
        case .leading: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .trailing: return "text.alignright"
        }
    }
}

/// One photo slot in a page's grid.
struct ImageCell: Codable, Equatable {
    var imageID: UUID?
    /// 1 = just covers the cell at the current rotation.
    var zoom: Double = 1
    /// Pan, as a fraction of the cell's width / height.
    var offsetX: Double = 0
    var offsetY: Double = 0
    /// Degrees, clockwise.
    var rotation: Double = 0
}

/// Text or a QR code floating above the photos.
struct Overlay: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case text, qr }

    var id = UUID()
    var kind: Kind
    var text: String
    /// Centre, as a fraction of the panel's width / height.
    var x: Double = 0.5
    var y: Double = 0.5
    var rotation: Double = 0
    var fontSize: Double = 20
    /// Installed font family. Empty = one of the built-in system designs below.
    var fontName = ""
    var design: FontDesign = .sans
    var bold = true
    var italic = false
    var color = RGBA.black
    var backdrop = false
    var alignment: TextAlign = .center
    var qrSize: Double = 72
}

extension Overlay {
    /// Tolerant decoding so documents saved by older versions keep opening.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(Kind.self, forKey: .kind),
                  text: try c.decodeIfPresent(String.self, forKey: .text) ?? "")
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? id
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? x
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? y
        rotation = try c.decodeIfPresent(Double.self, forKey: .rotation) ?? rotation
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? fontSize
        fontName = try c.decodeIfPresent(String.self, forKey: .fontName) ?? fontName
        design = try c.decodeIfPresent(FontDesign.self, forKey: .design) ?? design
        bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? bold
        italic = try c.decodeIfPresent(Bool.self, forKey: .italic) ?? italic
        color = try c.decodeIfPresent(RGBA.self, forKey: .color) ?? color
        backdrop = try c.decodeIfPresent(Bool.self, forKey: .backdrop) ?? backdrop
        alignment = try c.decodeIfPresent(TextAlign.self, forKey: .alignment) ?? alignment
        qrSize = try c.decodeIfPresent(Double.self, forKey: .qrSize) ?? qrSize
    }

    var font: Font {
        ZineFont.font(family: fontName, design: design, bold: bold, italic: italic, size: fontSize)
    }
}

enum ZineFont {
    /// Every font family installed on this Mac (hidden system families excluded).
    static let families: [String] = NSFontManager.shared.availableFontFamilies
        .filter { !$0.hasPrefix(".") }
        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

    /// Uses the family's real bold / italic faces when it has them, otherwise its regular face.
    static func font(family: String, design: FontDesign, bold: Bool, italic: Bool, size: Double) -> Font {
        if !family.isEmpty {
            let manager = NSFontManager.shared
            var traits: NSFontTraitMask = []
            if bold { traits.insert(.boldFontMask) }
            if italic { traits.insert(.italicFontMask) }
            let found = manager.font(withFamily: family, traits: traits, weight: bold ? 9 : 5, size: size)
                ?? manager.font(withFamily: family, traits: bold ? .boldFontMask : [], weight: bold ? 9 : 5, size: size)
                ?? manager.font(withFamily: family, traits: [], weight: 5, size: size)
            if let found { return Font(found as CTFont) }
        }
        let system = Font.system(size: size, weight: bold ? .bold : .regular, design: design.design)
        return italic ? system.italic() : system
    }
}

/// The content of one page, or of one merged two-page spread.
struct Panel: Codable, Equatable {
    static let maxCells = 16

    var cells: [ImageCell] = [ImageCell()]
    /// 0 = choose automatically.
    var columns = 0
    var squareCells = false
    /// false = borderless: photos run to the edge of the page.
    var bordered = true
    var margin: Double = 12
    var gap: Double = 6
    var background = RGBA.white
    var overlays: [Overlay] = []

    func rects(in size: CGSize) -> [CGRect] {
        GridLayout.rects(count: cells.count, columns: columns, in: size,
                         margin: bordered ? margin : 0, gap: gap, square: squareCells)
    }
}

extension Panel {
    /// Tolerant decoding so documents saved by older versions keep opening.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        cells = try c.decodeIfPresent([ImageCell].self, forKey: .cells) ?? cells
        columns = try c.decodeIfPresent(Int.self, forKey: .columns) ?? columns
        squareCells = try c.decodeIfPresent(Bool.self, forKey: .squareCells) ?? squareCells
        bordered = try c.decodeIfPresent(Bool.self, forKey: .bordered) ?? bordered
        margin = try c.decodeIfPresent(Double.self, forKey: .margin) ?? margin
        gap = try c.decodeIfPresent(Double.self, forKey: .gap) ?? gap
        background = try c.decodeIfPresent(RGBA.self, forKey: .background) ?? background
        overlays = try c.decodeIfPresent([Overlay].self, forKey: .overlays) ?? overlays
    }
}

struct Slot: Codable, Equatable {
    var merged = false
    var left = Panel()
    var right = Panel()
    var wide = Panel()
}

enum PanelPart: String, Codable { case left, right, wide }

struct PanelRef: Hashable {
    var slot: Int
    var part: PanelPart

    var pages: [Int] {
        let s = Imposition.pages(slot: slot)
        switch part {
        case .left: return [s.left]
        case .right: return [s.right]
        case .wide: return [s.left, s.right]
        }
    }

    var title: String {
        switch part {
        case .wide:
            return slot == 0
                ? "Wrap-around cover"
                : "Pages \(Imposition.shortName(pages[0]))–\(Imposition.shortName(pages[1])) spread"
        default:
            return Imposition.pageName(pages[0])
        }
    }

    var badge: String { pages.map(Imposition.shortName).joined(separator: " · ") }
}

/// One photo frame on one page.
struct CellAddress: Equatable {
    var ref: PanelRef
    var index: Int
}

enum Selection: Equatable {
    case none
    case panel(PanelRef)
    case cell(PanelRef, Int)
    case overlay(PanelRef, UUID)

    var panelRef: PanelRef? {
        switch self {
        case .none: return nil
        case .panel(let r), .cell(let r, _), .overlay(let r, _): return r
        }
    }
}

struct ZineData: Codable, Equatable {
    var paper: PaperSize = .letter
    var printGuides = true
    /// 0 = photos untouched, 1 = every photo brought to the same average brightness.
    var balance: Double = 0
    /// -1...1, lightens or darkens every photo together.
    var brightness: Double = 0
    /// Lay the zine out on a slightly smaller sheet so the printer's unprintable border
    /// can be trimmed off before folding.
    var trim = false
    /// Millimetres trimmed from each edge of the paper.
    var trimMM: Double = 6
    var format: ZineFormat = .eight
    /// Always holds enough slots for the largest format, so switching back and forth
    /// between 8 and 16 pages never loses content.
    var slots: [Slot] = Array(repeating: Slot(), count: ZineFormat.maxSlots)

    /// The paper as the zine uses it: landscape for 8 pages, portrait for 16.
    var paperSheet: CGSize {
        let landscape = paper.size
        return format.portraitSheet ? CGSize(width: landscape.height, height: landscape.width) : landscape
    }

    var trimInset: CGFloat { trim ? CGFloat(trimMM) * 72 / 25.4 : 0 }

    /// The sheet that gets folded: the paper, minus the trim if there is one.
    var sheetSize: CGSize {
        CGSize(width: paperSheet.width - trimInset * 2, height: paperSheet.height - trimInset * 2)
    }

    /// One folded zine page (upright) in points.
    var pageSize: CGSize {
        CGSize(width: sheetSize.width / CGFloat(format.columns),
               height: sheetSize.height / CGFloat(format.rows))
    }

    subscript(ref: PanelRef) -> Panel {
        get {
            let s = slots[ref.slot]
            switch ref.part {
            case .left: return s.left
            case .right: return s.right
            case .wide: return s.wide
            }
        }
        set {
            switch ref.part {
            case .left: slots[ref.slot].left = newValue
            case .right: slots[ref.slot].right = newValue
            case .wide: slots[ref.slot].wide = newValue
            }
        }
    }

    func panelSize(_ ref: PanelRef) -> CGSize {
        let p = pageSize
        return ref.part == .wide ? CGSize(width: p.width * 2, height: p.height) : p
    }

    var referencedImageIDs: Set<UUID> {
        var ids = Set<UUID>()
        for slot in slots {
            for panel in [slot.left, slot.right, slot.wide] {
                for cell in panel.cells {
                    if let id = cell.imageID { ids.insert(id) }
                }
            }
        }
        return ids
    }
}

extension ZineData {
    /// Tolerant decoding so documents saved by older versions keep opening.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        paper = try c.decodeIfPresent(PaperSize.self, forKey: .paper) ?? paper
        printGuides = try c.decodeIfPresent(Bool.self, forKey: .printGuides) ?? printGuides
        balance = try c.decodeIfPresent(Double.self, forKey: .balance) ?? balance
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? brightness
        trim = try c.decodeIfPresent(Bool.self, forKey: .trim) ?? trim
        trimMM = try c.decodeIfPresent(Double.self, forKey: .trimMM) ?? trimMM
        format = try c.decodeIfPresent(ZineFormat.self, forKey: .format) ?? format
        slots = try c.decodeIfPresent([Slot].self, forKey: .slots) ?? slots
        sanitize()
    }

    /// Photos on the pages that actually print (the hidden half of a merged/split slot is skipped).
    var visibleImageIDs: Set<UUID> {
        var ids = Set<UUID>()
        for slot in slots.prefix(format.slotCount) {
            for panel in slot.merged ? [slot.wide] : [slot.left, slot.right] {
                for cell in panel.cells {
                    if let id = cell.imageID { ids.insert(id) }
                }
            }
        }
        return ids
    }

    /// Per-photo tone curve exponent (output = input ^ power) for the Balance and Brightness
    /// sliders. Balance pulls each photo's average brightness toward the average of all the
    /// photos in the zine; Brightness then shifts everything together.
    func tonePowers() -> [UUID: Double] {
        guard balance > 0.001 || abs(brightness) > 0.001 else { return [:] }
        var samples: [UUID: [Float]] = [:]
        var means: [UUID: Double] = [:]
        for id in visibleImageIDs {
            let s = ImageStore.shared.lumaSamples(for: id)
            guard !s.isEmpty else { continue }
            samples[id] = s
            let mean = Double(s.reduce(0, +)) / Double(s.count)
            means[id] = min(max(mean, 0.03), 0.97)
        }
        guard !means.isEmpty else { return [:] }
        let average = means.values.reduce(0, +) / Double(means.count)

        var powers: [UUID: Double] = [:]
        for (id, mean) in means {
            let matched = mean * pow(average / mean, balance)
            let target = min(max(pow(matched, pow(2, -brightness)), 0.03), 0.97)
            powers[id] = ToneMath.power(for: samples[id] ?? [], target: target)
        }
        return powers
    }
}

enum ToneMath {
    /// Exponent p such that the mean of sample^p equals `target` (found by bisection).
    static func power(for samples: [Float], target: Double) -> Double {
        guard !samples.isEmpty else { return 1 }
        var lo = 0.25, hi = 4.0
        for _ in 0..<16 {
            let mid = (lo + hi) / 2
            var sum = 0.0
            for s in samples { sum += pow(Double(max(s, 0.0001)), mid) }
            if sum / Double(samples.count) > target { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }
}

/// How photos should be tone-adjusted when drawn; passed down through the environment.
struct ImageTone: Equatable {
    var powers: [UUID: Double] = [:]
    /// Printing uses every pixel; the screen uses a smaller copy so the sliders stay fluid.
    var fullResolution = false
}

private struct ImageToneKey: EnvironmentKey {
    static let defaultValue = ImageTone()
}

extension EnvironmentValues {
    var imageTone: ImageTone {
        get { self[ImageToneKey.self] }
        set { self[ImageToneKey.self] = newValue }
    }
}

extension ZineData {
    /// Moves a placed photo to another frame. `index == nil` means "anywhere on that page":
    /// the first empty frame, or a new one. A photo already in the target frame swaps back
    /// to where the moved one came from. Returns where the photo ended up.
    mutating func moveImage(from: CellAddress, to ref: PanelRef, index: Int?) -> CellAddress? {
        guard from.index < self[from.ref].cells.count,
              let id = self[from.ref].cells[from.index].imageID else { return nil }
        let moving = self[from.ref].cells[from.index]

        let destIndex: Int
        if let index, index < self[ref].cells.count {
            destIndex = index
        } else if let empty = self[ref].cells.firstIndex(where: { $0.imageID == nil }) {
            destIndex = empty
        } else if self[ref].cells.count < Panel.maxCells {
            self[ref].cells.append(ImageCell())
            destIndex = self[ref].cells.count - 1
        } else {
            return nil
        }
        let dest = CellAddress(ref: ref, index: destIndex)
        guard dest != from else { return nil }

        // Pan and scale belong to the old frame's shape, so only the rotation travels.
        let displaced = self[ref].cells[destIndex]
        self[ref].cells[destIndex] = ImageCell(imageID: id, rotation: moving.rotation)
        self[from.ref].cells[from.index] = displaced.imageID == nil
            ? ImageCell()
            : ImageCell(imageID: displaced.imageID, rotation: displaced.rotation)
        return dest
    }
}

// MARK: - Layout maths

enum GridLayout {
    /// Lays out `count` cells inside `size`. With `columns == 0` the column count that gives
    /// the largest cells is chosen. Square cells are centred as a block; otherwise each row
    /// stretches to fill the width, so a short last row gets wider photos.
    static func rects(count: Int, columns: Int, in size: CGSize,
                      margin: CGFloat, gap: CGFloat, square: Bool) -> [CGRect] {
        guard count > 0 else { return [] }
        let inset = min(margin, min(size.width, size.height) / 2 - 4)
        let area = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)

        func metrics(_ cols: Int) -> (rows: Int, cw: CGFloat, ch: CGFloat) {
            let rows = Int(ceil(Double(count) / Double(cols)))
            let cw = (area.width - gap * CGFloat(cols - 1)) / CGFloat(cols)
            let ch = (area.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            return (rows, max(cw, 1), max(ch, 1))
        }

        var cols = columns
        if cols <= 0 {
            var best = 1
            var bestScore: CGFloat = -1
            for c in 1...count {
                let m = metrics(c)
                let score = min(m.cw, m.ch)
                if score > bestScore + 0.01 {
                    best = c
                    bestScore = score
                }
            }
            cols = best
        }
        cols = min(cols, count)
        let m = metrics(cols)

        var rects: [CGRect] = []
        if square {
            let side = min(m.cw, m.ch)
            let totalH = side * CGFloat(m.rows) + gap * CGFloat(m.rows - 1)
            let y0 = area.midY - totalH / 2
            for r in 0..<m.rows {
                let n = min(cols, count - r * cols)
                let rowW = side * CGFloat(n) + gap * CGFloat(n - 1)
                let x0 = area.midX - rowW / 2
                for c in 0..<n {
                    rects.append(CGRect(x: x0 + (side + gap) * CGFloat(c),
                                        y: y0 + (side + gap) * CGFloat(r),
                                        width: side, height: side))
                }
            }
        } else {
            for r in 0..<m.rows {
                let n = min(cols, count - r * cols)
                let w = max((area.width - gap * CGFloat(n - 1)) / CGFloat(n), 1)
                for c in 0..<n {
                    rects.append(CGRect(x: area.minX + (w + gap) * CGFloat(c),
                                        y: area.minY + (m.ch + gap) * CGFloat(r),
                                        width: w, height: m.ch))
                }
            }
        }
        return rects
    }
}

enum CellMath {
    /// Smallest scale at which an image rotated by `degrees` still covers the whole cell.
    static func fillScale(image: CGSize, cell: CGSize, degrees: Double) -> CGFloat {
        guard image.width > 0, image.height > 0 else { return 1 }
        let t = degrees * .pi / 180
        let c = abs(cos(t)), s = abs(sin(t))
        let bw = cell.width * c + cell.height * s
        let bh = cell.width * s + cell.height * c
        return max(bw / image.width, bh / image.height)
    }

    /// Largest scale at which an image rotated by `degrees` is entirely visible in the cell.
    static func fitScale(image: CGSize, cell: CGSize, degrees: Double) -> CGFloat {
        guard image.width > 0, image.height > 0 else { return 1 }
        let t = degrees * .pi / 180
        let c = abs(cos(t)), s = abs(sin(t))
        let rw = image.width * c + image.height * s
        let rh = image.width * s + image.height * c
        return min(cell.width / rw, cell.height / rh)
    }

    /// Soft stops: an angle within `tolerance` of 0, 90, 180 or 270 degrees lands on it.
    static func snappedDegrees(_ d: Double, tolerance: Double = 5) -> Double {
        let nearest = (d / 90).rounded() * 90
        return abs(d - nearest) <= tolerance ? nearest : d
    }

    static func normalizedDegrees(_ d: Double) -> Double {
        var v = d.truncatingRemainder(dividingBy: 360)
        if v > 180 { v -= 360 }
        if v <= -180 { v += 360 }
        return v
    }
}
