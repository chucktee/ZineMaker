import SwiftUI
import PhotosUI

struct InspectorView: View {
    @Binding var zine: ZineData
    @Binding var selection: Selection

    @State private var printerName = ""
    @State private var printerPapers: [PaperSize] = []

    private var knownPapers: [PaperSize] { PaperSize.standard + printerPapers }

    var body: some View {
        Form {
            if let ref = selection.panelRef {
                panelSection(ref)
                switch selection {
                case .cell(_, let i) where i < zine[ref].cells.count:
                    CellInspector(cell: cellBinding(ref, i), index: i, cellSize: cellSize(ref, i))
                case .overlay(_, let id) where zine[ref].overlays.contains(where: { $0.id == id }):
                    OverlayInspector(overlay: overlayBinding(ref, id)) {
                        zine[ref].overlays.removeAll { $0.id == id }
                        selection = .panel(ref)
                    }
                default:
                    EmptyView()
                }
            } else {
                Section("Getting started") {
                    Text("Click a page to set it up. Drop photos from Finder onto any page, drag a photo to reposition it, and pinch or twist on the trackpad to scale and rotate.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            documentSection
        }
        .formStyle(.grouped)
    }

    // MARK: Page

    @ViewBuilder
    private func panelSection(_ ref: PanelRef) -> some View {
        let place = Imposition.pages(slot: ref.slot)
        Section(ref.title) {
            Toggle(ref.slot == 0
                   ? "One landscape image across back + front cover"
                   : "One landscape spread across pages \(Imposition.shortName(place.left))–\(Imposition.shortName(place.right))",
                   isOn: mergedBinding(ref))

            Stepper("Photos: \(zine[ref].cells.count)", value: countBinding(ref), in: 0...Panel.maxCells)

            Picker("Columns", selection: $zine[ref].columns) {
                Text("Auto").tag(0)
                ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
            }
            Toggle("Square photos", isOn: $zine[ref].squareCells)
            Picker("Edges", selection: $zine[ref].bordered) {
                Text("Border").tag(true)
                Text("Borderless").tag(false)
            }
            .pickerStyle(.segmented)
            if zine[ref].bordered {
                Slider(value: $zine[ref].margin, in: 2...40) { Text("Border width") }
            }
            Slider(value: $zine[ref].gap, in: 0...24) { Text("Gap between photos") }
            ColorPicker(zine[ref].bordered ? "Border colour" : "Background", selection: $zine[ref].background.asColor)

            HStack {
                Button("Add Photos…") {
                    addPhotos(ImageImport.chooseFiles(multiple: true), to: ref)
                }
                Button("Add Text") {
                    let overlay = Overlay(kind: .text, text: "Your text")
                    zine[ref].overlays.append(overlay)
                    selection = .overlay(ref, overlay.id)
                }
                Button("Add QR") {
                    var overlay = Overlay(kind: .qr, text: "https://example.com")
                    overlay.y = 0.8
                    zine[ref].overlays.append(overlay)
                    selection = .overlay(ref, overlay.id)
                }
            }
            .controlSize(.small)
        }
    }

    private func mergedBinding(_ ref: PanelRef) -> Binding<Bool> {
        Binding(
            get: { zine.slots[ref.slot].merged },
            set: { merged in
                zine.slots[ref.slot].merged = merged
                selection = .panel(PanelRef(slot: ref.slot, part: merged ? .wide : .left))
            }
        )
    }

    private func countBinding(_ ref: PanelRef) -> Binding<Int> {
        Binding(
            get: { zine[ref].cells.count },
            set: { count in
                var cells = zine[ref].cells
                while cells.count < count { cells.append(ImageCell()) }
                if cells.count > count { cells.removeLast(cells.count - count) }
                zine[ref].cells = cells
                if case .cell(_, let i) = selection, i >= count { selection = .panel(ref) }
            }
        )
    }

    /// Fills empty cells first, then grows the grid.
    private func addPhotos(_ ids: [UUID], to ref: PanelRef) {
        var panel = zine[ref]
        for id in ids {
            if let empty = panel.cells.firstIndex(where: { $0.imageID == nil }) {
                panel.cells[empty] = ImageCell(imageID: id)
            } else if panel.cells.count < Panel.maxCells {
                panel.cells.append(ImageCell(imageID: id))
            }
        }
        zine[ref] = panel
    }

    private func cellBinding(_ ref: PanelRef, _ i: Int) -> Binding<ImageCell> {
        Binding(
            get: { i < zine[ref].cells.count ? zine[ref].cells[i] : ImageCell() },
            set: { if i < zine[ref].cells.count { zine[ref].cells[i] = $0 } }
        )
    }

    private func overlayBinding(_ ref: PanelRef, _ id: UUID) -> Binding<Overlay> {
        Binding(
            get: { zine[ref].overlays.first { $0.id == id } ?? Overlay(kind: .text, text: "") },
            set: { new in
                if let idx = zine[ref].overlays.firstIndex(where: { $0.id == id }) {
                    zine[ref].overlays[idx] = new
                }
            }
        )
    }

    private func cellSize(_ ref: PanelRef, _ i: Int) -> CGSize {
        let rects = zine[ref].rects(in: zine.panelSize(ref))
        return i < rects.count ? rects[i].size : CGSize(width: 1, height: 1)
    }

    // MARK: Document

    /// Slider plus an editable number (-100...100 or 0...100), so an exact value such as 0
    /// can be typed or stepped to.
    private func toneRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                         low: String, high: String, help: String) -> some View {
        let percent = Binding<Double>(
            get: { (value.wrappedValue * 100).rounded() },
            set: { value.wrappedValue = min(max($0 / 100, range.lowerBound), range.upperBound) }
        )
        return HStack(spacing: 6) {
            Slider(value: value, in: range) {
                Text(title)
            } minimumValueLabel: {
                Image(systemName: low).foregroundStyle(.secondary)
            } maximumValueLabel: {
                Image(systemName: high).foregroundStyle(.secondary)
            }
            TextField(title, value: percent, format: .number.precision(.fractionLength(0)))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 46)
            Stepper(title, value: percent, in: (range.lowerBound * 100)...(range.upperBound * 100), step: 1)
                .labelsHidden()
        }
        .help(help)
    }

    @ViewBuilder
    private var documentSection: some View {
        Section("All photos") {
            toneRow("Balance", value: $zine.balance, range: 0...1,
                    low: "circle.lefthalf.filled", high: "equal.circle",
                    help: "Evens out brightness between photos: lightens the dark ones and darkens the light ones until they match")
            toneRow("Brightness", value: $zine.brightness, range: -1...1,
                    low: "sun.min", high: "sun.max",
                    help: "Lightens or darkens every photo together")
            if zine.balance != 0 || zine.brightness != 0 {
                Button("Reset") {
                    zine.balance = 0
                    zine.brightness = 0
                }
                .controlSize(.small)
            }
        }
        Section("Sheet") {
            Picker("Format", selection: formatBinding) {
                ForEach(ZineFormat.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Paper Size", selection: $zine.paper) {
                if !knownPapers.contains(zine.paper) {
                    Text(zine.paper.label).tag(zine.paper)
                }
                Section("Standard") {
                    ForEach(PaperSize.standard) { Text($0.label).tag($0) }
                }
                if !printerPapers.isEmpty {
                    Section(printerName) {
                        ForEach(printerPapers) { Text($0.label).tag($0) }
                    }
                }
            }
            .onAppear {
                let found = PrinterPapers.current()
                printerName = found.printer
                printerPapers = found.papers
            }
            Toggle("Fold & cut marks", isOn: $zine.printGuides)
                .help("Shows the fold and cut lines in the layout and prints fine marks for them. Off hides them in both places.")
            Toggle("Adjust fold lines for trimming the printer's border", isOn: $zine.trim)
            if zine.trim {
                Slider(value: $zine.trimMM, in: 3...12, step: 0.5) {
                    Text(String(format: "Border %.1f mm", zine.trimMM))
                }
                Text("The app does not remove the border — you do, with scissors or a cutter. This moves the fold and cut lines to where they belong once that much is trimmed from every edge, and prints a line to trim along. Set it a little wider than the border your printer leaves.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("How to fold") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(foldingSteps.enumerated()), id: \.offset) { i, step in
                        Text("\(i + 1). \(step)")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Switching format keeps every page's content; pages 7–14 simply hide in 8-page mode.
    private var formatBinding: Binding<ZineFormat> {
        Binding(
            get: { zine.format },
            set: { new in
                zine.format = new
                selection = .none
            }
        )
    }

    private var foldingSteps: [String] {
        var steps: [String] = []
        switch zine.format {
        case .eight:
            steps.append("Print landscape at 100% — turn off any “scale to fit”.")
            if zine.trim { steps.append("Cut along the printed trim line on all four edges.") }
            steps += [
                "Fold in half the long way, then unfold. Fold in half the short way, then fold each end back to that fold so you have 8 panels. Unfold.",
                "Fold in half the short way again and cut from the folded edge along the centre crease to the next fold (the red line).",
                "Unfold, fold the long way with the printing outside, and push the two ends together so the cut opens into a diamond.",
                "Keep pushing until it makes a plus shape, then wrap the pages around so the front cover is on top.",
            ]
        case .sixteen:
            steps.append("Print portrait at 100% — turn off any “scale to fit”.")
            if zine.trim { steps.append("Cut along the printed trim line on all four edges.") }
            steps += [
                "Crease a 4 × 4 grid: fold in half and in half again, in both directions. Unfold flat.",
                "Cut the red lines: an I shape in the middle (the centre line down the two middle rows, with a crossbar above and below it across the two middle columns), plus one panel in from each side along the centre line.",
                "Fold the top row back behind the second row, and the third row back behind the bottom row, printing outside. You now have two strips joined in the middle.",
                "Fold each strip like an 8-page zine: push its ends together so its slit opens, and collapse it into a small booklet. The top one runs front cover to page 6, the bottom one pages 7 to 14.",
                "Fold the bottom booklet up behind the top one so it tucks in front of the back cover. Page 6 backs onto page 7, and page 14 onto the back cover.",
            ]
        }
        return steps
    }
}

// MARK: - Photo

private struct CellInspector: View {
    @Binding var cell: ImageCell
    let index: Int
    let cellSize: CGSize

    @State private var photoItem: PhotosPickerItem?

    private var imageSize: CGSize? {
        cell.imageID.flatMap { ImageStore.shared.image(for: $0)?.size }
    }

    var body: some View {
        Section("Photo \(index + 1)") {
            HStack {
                Button(cell.imageID == nil ? "Choose File…" : "Replace…") {
                    if let id = ImageImport.chooseFiles(multiple: false).first {
                        cell = ImageCell(imageID: id)
                    }
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Text("Photos Library…")
                }
                if cell.imageID != nil {
                    Button("Remove", role: .destructive) { cell = ImageCell() }
                }
            }
            .controlSize(.small)

            if cell.imageID != nil {
                Slider(value: $cell.zoom, in: 0.2...6) { Text("Scale") }
                Slider(value: snapping($cell.rotation), in: -180...180) { Text("Rotate") }
                    .help("Rotate. It catches at 0°, 90°, 180° and 270°.")
                HStack {
                    Button { rotate(-90) } label: { Image(systemName: "rotate.left") }
                        .help("Rotate 90° left")
                    Button { rotate(90) } label: { Image(systemName: "rotate.right") }
                        .help("Rotate 90° right")
                    Button("Straighten") { cell.rotation = 0 }
                    Spacer()
                    Button("Fill") { cell.zoom = 1; cell.offsetX = 0; cell.offsetY = 0 }
                        .help("Cover the whole frame")
                    Button("Fit") { fit() }
                        .help("Show the whole photo")
                }
                .controlSize(.small)
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                let raw = try? await item.loadTransferable(type: Data.self)
                let id = raw.flatMap { ImageStore.normalized(data: $0) }.map { ImageStore.shared.add($0) }
                await MainActor.run {
                    if let id { cell = ImageCell(imageID: id) }
                    photoItem = nil
                }
            }
        }
    }

    private func rotate(_ delta: Double) {
        cell.rotation = CellMath.normalizedDegrees(cell.rotation + delta)
    }

    private func fit() {
        guard let imageSize else { return }
        let fill = CellMath.fillScale(image: imageSize, cell: cellSize, degrees: cell.rotation)
        let fit = CellMath.fitScale(image: imageSize, cell: cellSize, degrees: cell.rotation)
        cell.zoom = max(Double(fit / fill), 0.2)
        cell.offsetX = 0
        cell.offsetY = 0
    }
}

// MARK: - Text / QR

private struct OverlayInspector: View {
    @Binding var overlay: Overlay
    let onDelete: () -> Void

    @State private var showingFonts = false

    var body: some View {
        Section(overlay.kind == .text ? "Text" : "QR code") {
            switch overlay.kind {
            case .text:
                TextEditor(text: $overlay.text)
                    .font(.body)
                    .frame(height: 70)
                Slider(value: $overlay.fontSize, in: 5...120) { Text("Size") }
                fontSamples
                Button {
                    showingFonts = true
                } label: {
                    HStack {
                        Text("All Fonts")
                        Spacer()
                        Text(overlay.fontName.isEmpty ? "Choose…" : overlay.fontName)
                            .font(ZineFont.font(family: overlay.fontName, design: overlay.design,
                                                bold: false, italic: false, size: 14))
                            .lineLimit(1)
                            .foregroundStyle(overlay.fontName.isEmpty ? Color.secondary : Color.primary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showingFonts, arrowEdge: .leading) {
                    FontBrowser(selection: $overlay.fontName, sample: overlay.text)
                }
                HStack {
                    Toggle(isOn: $overlay.bold) { Image(systemName: "bold") }
                    Toggle(isOn: $overlay.italic) { Image(systemName: "italic") }
                    Spacer()
                    Picker("Alignment", selection: $overlay.alignment) {
                        ForEach(TextAlign.allCases) { Image(systemName: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                .toggleStyle(.button)
                ColorPicker("Colour", selection: $overlay.color.asColor)
                Toggle("Backdrop for legibility", isOn: $overlay.backdrop)
            case .qr:
                TextField("Link or text", text: $overlay.text, axis: .vertical)
                    .lineLimit(1...4)
                Slider(value: $overlay.qrSize, in: 36...220) { Text("Size") }
                Text(String(format: "%.2f in wide — keep it above about 0.8 in so phones can scan it.",
                            overlay.qrSize / 72))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Slider(value: snapping($overlay.rotation), in: -180...180) { Text("Rotate") }
                    .help("Rotate. It catches at 0°, 90°, 180° and 270°.")
            HStack {
                Button { rotate(-90) } label: { Image(systemName: "rotate.left") }
                Button { rotate(90) } label: { Image(systemName: "rotate.right") }
                Button("Straighten") { overlay.rotation = 0 }
                Spacer()
                Button("Delete", role: .destructive, action: onDelete)
            }
            .controlSize(.small)
        }
    }

    /// One tile per font, each drawn in that font with the current bold / italic setting.
    private var fontSamples: some View {
        HStack(spacing: 6) {
            ForEach(FontDesign.allCases) { design in
                let selected = overlay.fontName.isEmpty && overlay.design == design
                Button {
                    overlay.design = design
                    overlay.fontName = ""
                } label: {
                    VStack(spacing: 1) {
                        Text("Aa")
                            .font(.system(size: 22, weight: overlay.bold ? .bold : .regular, design: design.design))
                            .italic(overlay.italic)
                        Text(design.name)
                            .font(.system(size: 10, design: design.design))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(selected ? Color.accentColor : Color.gray.opacity(0.15)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(design.name) font")
            }
        }
    }

    private func rotate(_ delta: Double) {
        overlay.rotation = CellMath.normalizedDegrees(overlay.rotation + delta)
    }
}

// MARK: - Font browser

/// Searchable list of every installed font family, each row drawn in its own font.
private struct FontBrowser: View {
    @Binding var selection: String
    let sample: String

    @State private var search = ""

    private var families: [String] {
        search.isEmpty
            ? ZineFont.families
            : ZineFont.families.filter { $0.localizedCaseInsensitiveContains(search) }
    }

    /// First line of the user's own text, so the sample shows what they will actually get.
    private var sampleText: String {
        let line = sample.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.trimmingCharacters(in: .whitespaces).isEmpty ? "The quick brown fox" : String(line.prefix(28))
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search \(ZineFont.families.count) fonts", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(10)
            Divider()
            ScrollViewReader { proxy in
                List(families, id: \.self) { family in
                    Button {
                        selection = family
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(sampleText)
                                    .font(ZineFont.font(family: family, design: .sans,
                                                        bold: false, italic: false, size: 18))
                                    .lineLimit(1)
                                Text(family)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if family == selection {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .id(family)
                }
                .listStyle(.plain)
                .onAppear {
                    if !selection.isEmpty { proxy.scrollTo(selection, anchor: .center) }
                }
            }
        }
        .frame(width: 340, height: 460)
    }
}

/// A rotation binding whose slider catches at the quarter turns.
private func snapping(_ value: Binding<Double>) -> Binding<Double> {
    Binding(get: { value.wrappedValue },
            set: { value.wrappedValue = CellMath.snappedDegrees($0) })
}
