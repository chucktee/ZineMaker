import SwiftUI
import UniformTypeIdentifiers

private let panelSpace = "panel"

extension UTType {
    /// Drag type for moving a placed photo between frames inside the app.
    static let zineCell = UTType(exportedAs: "local.zinemaker.cell")
}

/// The frame a photo is currently being dragged out of.
enum CellDrag {
    static var source: CellAddress?

    static func isMove(_ providers: [NSItemProvider]) -> Bool {
        providers.contains { $0.hasItemConformingToTypeIdentifier(UTType.zineCell.identifier) }
    }
}

private struct MoveCellKey: EnvironmentKey {
    static let defaultValue: (CellAddress, PanelRef, Int?) -> Void = { _, _, _ in }
}

extension EnvironmentValues {
    /// Moves a placed photo to (page, frame); a nil frame means anywhere on that page.
    var moveCell: (CellAddress, PanelRef, Int?) -> Void {
        get { self[MoveCellKey.self] }
        set { self[MoveCellKey.self] = newValue }
    }
}

/// One page (or merged spread), drawn upright in its own coordinate system.
struct PanelView: View {
    @Binding var panel: Panel
    let ref: PanelRef
    let size: CGSize
    @Binding var selection: Selection
    let editing: Bool

    @Environment(\.moveCell) private var moveCell

    /// Drop targets are AppKit-backed, which ImageRenderer cannot draw, so printing and the
    /// preview get the bare content.
    var body: some View {
        if editing {
            content
                .onDrop(of: [.zineCell, .fileURL, .image], isTargeted: nil) { providers in
                    if CellDrag.isMove(providers) {
                        guard let source = CellDrag.source else { return false }
                        CellDrag.source = nil
                        DispatchQueue.main.async { moveCell(source, ref, nil) }
                        return true
                    }
                    ImageImport.load(providers: providers) { place($0, startingAt: 0) }
                    return true
                }
        } else {
            content.allowsHitTesting(false)
        }
    }

    private var content: some View {
        let rects = panel.rects(in: size)
        return ZStack(alignment: .topLeading) {
            panel.background.color
                .onTapGesture { selection = .panel(ref) }

            ForEach(Array(rects.enumerated()), id: \.offset) { i, rect in
                CellView(cell: cellBinding(i), size: rect.size,
                         address: CellAddress(ref: ref, index: i),
                         isSelected: selection == .cell(ref, i), editing: editing,
                         onSelect: { selection = .cell(ref, i) },
                         onImages: { place($0, startingAt: i) },
                         onMoveHere: { source in moveCell(source, ref, i) })
                    .offset(x: rect.minX, y: rect.minY)
            }

            ForEach(panel.overlays) { overlay in
                OverlayView(overlay: overlayBinding(overlay.id), panelSize: size,
                            isSelected: selection == .overlay(ref, overlay.id), editing: editing,
                            onSelect: { selection = .overlay(ref, overlay.id) })
            }

            if editing {
                badge
                if selection.panelRef == ref {
                    Rectangle()
                        .strokeBorder(Color.accentColor, lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .coordinateSpace(name: panelSpace)
    }

    /// Page label with an arrow pointing at the top of the page, so the orientation on the
    /// sheet is obvious even where the page is printed upside down.
    private var badge: some View {
        HStack(spacing: 2) {
            Image(systemName: "arrow.up")
            Text(ref.badge)
        }
        .font(.system(size: 7, weight: .bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .padding(.top, size.height * 0.2)
        .frame(width: size.width, height: size.height, alignment: .top)
        .allowsHitTesting(false)
    }

    private func cellBinding(_ i: Int) -> Binding<ImageCell> {
        Binding(
            get: { i < panel.cells.count ? panel.cells[i] : ImageCell() },
            set: { if i < panel.cells.count { panel.cells[i] = $0 } }
        )
    }

    private func overlayBinding(_ id: UUID) -> Binding<Overlay> {
        Binding(
            get: { panel.overlays.first { $0.id == id } ?? Overlay(kind: .text, text: "") },
            set: { new in
                if let idx = panel.overlays.firstIndex(where: { $0.id == id }) {
                    panel.overlays[idx] = new
                }
            }
        )
    }

    /// Dropped photos are added to the page: they fill empty frames first (the one they were
    /// dropped on, if it is empty, then the others) and the grid grows for the rest. A photo
    /// already on the page is only replaced when the page is full.
    private func place(_ ids: [UUID], startingAt start: Int) {
        guard !ids.isEmpty else { return }
        var remaining = ids[...]
        var firstPlaced: Int?
        let count = panel.cells.count
        let order = Array(min(start, count)..<count) + Array(0..<min(start, count))
        for idx in order {
            guard let id = remaining.first else { break }
            if panel.cells[idx].imageID == nil {
                panel.cells[idx] = ImageCell(imageID: id)
                remaining = remaining.dropFirst()
                if firstPlaced == nil { firstPlaced = idx }
            }
        }
        while let id = remaining.first, panel.cells.count < Panel.maxCells {
            panel.cells.append(ImageCell(imageID: id))
            remaining = remaining.dropFirst()
            if firstPlaced == nil { firstPlaced = panel.cells.count - 1 }
        }
        if firstPlaced == nil, let id = remaining.first, start < panel.cells.count {
            panel.cells[start] = ImageCell(imageID: id)
            firstPlaced = start
        }
        if let firstPlaced { selection = .cell(ref, firstPlaced) }
    }
}

// MARK: - Photo cell

struct CellView: View {
    @Binding var cell: ImageCell
    let size: CGSize
    let address: CellAddress
    let isSelected: Bool
    let editing: Bool
    let onSelect: () -> Void
    let onImages: ([UUID]) -> Void
    let onMoveHere: (CellAddress) -> Void

    @State private var hovering = false
    @State private var drag: CGSize = .zero
    @State private var liveZoom: CGFloat = 1
    @State private var liveRotation: Double = 0

    @Environment(\.imageTone) private var tone

    private var image: NSImage? {
        guard let id = cell.imageID else { return nil }
        return ImageStore.shared.image(for: id, power: tone.powers[id] ?? 1,
                                       fullResolution: tone.fullResolution)
    }

    /// Printing and the flip-through preview draw only the photo: gestures and drop targets
    /// are AppKit-backed and ImageRenderer cannot draw them (it paints a warning sign instead).
    var body: some View {
        let image = self.image
        if editing {
            interactive(image)
        } else {
            content(image)
        }
    }

    private func content(_ image: NSImage?) -> some View {
        ZStack {
            if let image, image.size.width > 0, image.size.height > 0 {
                let rotation = cell.rotation + liveRotation
                let scale = CellMath.fillScale(image: image.size, cell: size, degrees: rotation)
                    * cell.zoom * liveZoom
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: image.size.width * scale, height: image.size.height * scale)
                    .rotationEffect(.degrees(rotation))
                    .offset(x: cell.offsetX * size.width + drag.width,
                            y: cell.offsetY * size.height + drag.height)
            } else if editing {
                placeholder
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func interactive(_ image: NSImage?) -> some View {
        content(image)
        .contentShape(Rectangle())
        .overlay {
            if editing && isSelected {
                Rectangle().strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .overlay(alignment: .topLeading) {
            if editing, let image, isSelected || hovering {
                moveHandle(image)
            }
        }
        .onHover { hovering = $0 }
        .onTapGesture { onSelect() }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                if image == nil { onImages(ImageImport.chooseFiles(multiple: true)) }
            }
        )
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .named(panelSpace))
                .onChanged { value in
                    if !isSelected { onSelect() }
                    if image != nil { drag = value.translation }
                }
                .onEnded { value in
                    if image != nil {
                        cell.offsetX += value.translation.width / size.width
                        cell.offsetY += value.translation.height / size.height
                    }
                    drag = .zero
                }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { liveZoom = $0.magnification }
                .onEnded { value in
                    cell.zoom = min(max(cell.zoom * value.magnification, 0.2), 8)
                    liveZoom = 1
                }
        )
        .simultaneousGesture(
            RotateGesture(minimumAngleDelta: .degrees(6))
                .onChanged {
                    liveRotation = CellMath.snappedDegrees(cell.rotation + $0.rotation.degrees) - cell.rotation
                }
                .onEnded { value in
                    cell.rotation = CellMath.normalizedDegrees(
                        CellMath.snappedDegrees(cell.rotation + value.rotation.degrees))
                    liveRotation = 0
                }
        )
        .onDrop(of: [.zineCell, .fileURL, .image], isTargeted: nil) { providers in
            if CellDrag.isMove(providers) {
                guard let source = CellDrag.source else { return false }
                CellDrag.source = nil
                DispatchQueue.main.async { onMoveHere(source) }
                return true
            }
            ImageImport.load(providers: providers, completion: onImages)
            return true
        }
    }

    /// Dragging the photo itself pans it inside its frame, so moving it to another frame
    /// or page starts from this handle instead.
    private func moveHandle(_ image: NSImage) -> some View {
        Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .background(Circle().fill(Color.accentColor))
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 0.75))
            .padding(3)
            .onDrag {
                CellDrag.source = address
                let provider = NSItemProvider()
                provider.registerDataRepresentation(forTypeIdentifier: UTType.zineCell.identifier,
                                                    visibility: .ownProcess) { done in
                    done(Data(), nil)
                    return nil
                }
                return provider
            } preview: {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 96, height: 96)
            }
            .help("Drag to move this photo to another frame or page")
    }

    private var placeholder: some View {
        let side = min(size.width, size.height)
        return ZStack {
            Rectangle()
                .fill(Color.gray.opacity(0.12))
            Rectangle()
                .strokeBorder(Color.gray.opacity(0.6), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            VStack(spacing: 2) {
                Image(systemName: "photo")
                    .font(.system(size: min(max(side * 0.22, 8), 28)))
                if side > 70 {
                    Text("Drop a photo\nor double-click")
                        .font(.system(size: 7))
                        .multilineTextAlignment(.center)
                }
            }
            .foregroundStyle(Color.gray)
        }
    }
}

// MARK: - Text / QR overlay

struct OverlayView: View {
    @Binding var overlay: Overlay
    let panelSize: CGSize
    let isSelected: Bool
    let editing: Bool
    let onSelect: () -> Void

    @State private var drag: CGSize = .zero

    var body: some View {
        content
            .overlay {
                if editing && isSelected {
                    Rectangle()
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        .padding(-3)
                }
            }
            .rotationEffect(.degrees(overlay.rotation))
            .onTapGesture { onSelect() }
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named(panelSpace))
                    .onChanged { value in
                        if !isSelected { onSelect() }
                        drag = value.translation
                    }
                    .onEnded { value in
                        overlay.x = min(max(overlay.x + value.translation.width / panelSize.width, 0), 1)
                        overlay.y = min(max(overlay.y + value.translation.height / panelSize.height, 0), 1)
                        drag = .zero
                    }
            )
            .position(x: overlay.x * panelSize.width + drag.width,
                      y: overlay.y * panelSize.height + drag.height)
    }

    @ViewBuilder
    private var content: some View {
        switch overlay.kind {
        case .text:
            let backdrop = overlay.color.luminance > 0.5 ? Color.black : Color.white
            Text(overlay.text.isEmpty && editing ? "Text" : overlay.text)
                .font(overlay.font)
                .foregroundStyle(overlay.color.color)
                .multilineTextAlignment(overlay.alignment.alignment)
                .fixedSize()
                .padding(overlay.backdrop ? overlay.fontSize * 0.3 : 0)
                .background(overlay.backdrop ? backdrop.opacity(0.78) : Color.clear)
                .contentShape(Rectangle())
        case .qr:
            QRCodeView(text: overlay.text, size: overlay.qrSize)
        }
    }
}
