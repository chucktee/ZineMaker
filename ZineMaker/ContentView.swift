import SwiftUI

enum ViewMode: Hashable { case sheet, reading }

struct ContentView: View {
    @Binding var document: ZineDocument

    @State private var selection: Selection = .none
    @State private var viewMode: ViewMode = .sheet
    /// Print sheet turned 180° so the upside-down row reads upright.
    @State private var flipped = false
    @State private var previewing = false

    var body: some View {
        HStack(spacing: 0) {
            canvas
            Divider()
            InspectorView(zine: $document.zine, selection: $selection)
                .frame(width: 320)
        }
        .frame(minWidth: 940, minHeight: 580)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $viewMode) {
                    Text("Print Sheet").tag(ViewMode.sheet)
                    Text("Reading Order").tag(ViewMode.reading)
                }
                .pickerStyle(.segmented)
                .help("Print Sheet shows the page as it prints. Reading Order shows every spread upright.")
            }
            ToolbarItemGroup {
                Button {
                    selection = .none
                    previewing = true
                } label: {
                    Label("Preview", systemImage: "book")
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .help("Flip through the folded zine (⇧⌘P)")
                Button {
                    withAnimation(.easeInOut(duration: 0.45)) { flipped.toggle() }
                } label: {
                    Label("Flip Sheet", systemImage: "arrow.up.arrow.down")
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(viewMode != .sheet)
                .help("Turn the sheet around so the other row of pages is upright (⇧⌘F)")
                Toggle(isOn: $document.zine.printGuides) {
                    Label("Fold & Cut Marks", systemImage: "squareshape.split.2x2.dotted")
                }
                .help("Show fold and cut marks in the layout and print them")
                Button {
                    ZinePrinter.exportPDF(document.zine)
                } label: {
                    Label("Export PDF", systemImage: "square.and.arrow.up")
                }
                .help("Export the print sheet as a PDF")
                Button {
                    ZinePrinter.print(document.zine)
                } label: {
                    Label("Print", systemImage: "printer")
                }
                .help("Print the sheet")
            }
        }
        .overlay {
            if previewing {
                PreviewView(zine: document.zine) { previewing = false }
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: previewing)
        .focusedSceneValue(\.zine, $document.zine)
        .onDeleteCommand(perform: deleteSelection)
    }

    private var canvas: some View {
        GeometryReader { geo in
            let content = viewMode == .sheet
                ? document.zine.paperSheet
                : ReadingView.size(for: document.zine)
            let zoom = max(0.1, min((geo.size.width - 56) / content.width,
                                    (geo.size.height - 56) / content.height))
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                    .onTapGesture { selection = .none }
                Group {
                    if viewMode == .sheet {
                        PaperView(zine: $document.zine, selection: $selection,
                                  mode: .edit(guides: document.zine.printGuides))
                            .background(Color.white.shadow(color: .black.opacity(0.35), radius: 5))
                            .rotationEffect(.degrees(flipped ? 180 : 0))
                    } else {
                        ReadingView(zine: $document.zine, selection: $selection)
                    }
                }
                .frame(width: content.width, height: content.height)
                .scaleEffect(zoom)
                .frame(width: content.width * zoom, height: content.height * zoom)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .environment(\.imageTone, ImageTone(powers: document.zine.tonePowers()))
            .environment(\.moveCell) { source, ref, index in
                if let dest = document.zine.moveImage(from: source, to: ref, index: index) {
                    selection = .cell(dest.ref, dest.index)
                }
            }
        }
    }

    private func deleteSelection() {
        switch selection {
        case .cell(let ref, let i) where i < document.zine[ref].cells.count:
            document.zine[ref].cells[i] = ImageCell()
        case .overlay(let ref, let id):
            document.zine[ref].overlays.removeAll { $0.id == id }
            selection = .panel(ref)
        default:
            break
        }
    }
}
