import SwiftUI
import PDFKit

@MainActor
enum ZinePrinter {
    /// Renders the sheet as a single-page vector PDF at the exact paper size.
    static func pdfData(for zine: ZineData) -> Data? {
        let size = zine.paperSheet
        let view = PaperView(zine: .constant(zine), selection: .constant(.none), mode: .print)
            .environment(\.imageTone, ImageTone(powers: zine.tonePowers(), fullResolution: true))
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(size)

        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        renderer.render(rasterizationScale: 4) { _, draw in
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    static func print(_ zine: ZineData) {
        guard let data = pdfData(for: zine), let pdf = PDFDocument(data: data) else { return }
        let size = zine.paperSheet
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        let orientation: NSPrintInfo.PaperOrientation = zine.format.portraitSheet ? .portrait : .landscape
        info.orientation = orientation
        info.paperSize = size
        // Ask for the exact paper the user picked (matters for borderless variants, which
        // share their dimensions with the ordinary one). Fall back to plain dimensions if
        // the current printer does not know that paper.
        if let id = zine.paper.paperID {
            info.paperName = NSPrinter.PaperName(rawValue: id)
            let got = info.paperSize
            let matches = abs(max(got.width, got.height) - max(size.width, size.height)) < 2
                && abs(min(got.width, got.height) - min(size.width, size.height)) < 2
            if !matches { info.paperSize = size }
            info.orientation = orientation
        }
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        info.scalingFactor = 1

        // No scaling: the fold lines must land exactly on quarters and halves of the paper.
        guard let operation = pdf.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: true) else {
            return
        }
        operation.jobTitle = "Zine"
        if let window = NSApp.keyWindow {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
    }

    static func exportPDF(_ zine: ZineData) {
        guard let data = pdfData(for: zine) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "Zine.pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// Paper sizes offered by the Mac's current (default) printer.
enum PrinterPapers {
    static func current() -> (printer: String, papers: [PaperSize]) {
        let info = NSPrintInfo.shared
        let session = PMPrintSession(info.pmPrintSession())
        var printerRef: PMPrinter?
        guard PMSessionGetCurrentPrinter(session, &printerRef) == noErr, let printer = printerRef else {
            return ("", [])
        }
        let printerName = (PMPrinterGetName(printer) as String?) ?? "Printer"

        var listRef: Unmanaged<CFArray>?
        guard PMPrinterGetPaperList(printer, &listRef) == noErr,
              let list = listRef?.takeUnretainedValue() else { return (printerName, []) }

        var papers: [PaperSize] = []
        var seen = Set<String>()
        for i in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, i) else { continue }
            let paper = PMPaper(raw)
            var width = 0.0, height = 0.0
            guard PMPaperGetWidth(paper, &width) == noErr, PMPaperGetHeight(paper, &height) == noErr,
                  width > 72, height > 72 else { continue }

            var idRef: Unmanaged<CFString>?
            let paperID = PMPaperGetID(paper, &idRef) == noErr
                ? idRef?.takeUnretainedValue() as String? : nil
            var nameRef: Unmanaged<CFString>?
            let name = PMPaperCreateLocalizedName(paper, printer, &nameRef) == noErr
                ? nameRef?.takeRetainedValue() as String? : nil

            let entry = PaperSize(name: name ?? paperID ?? "Paper", width: width, height: height, paperID: paperID)
            if seen.insert(entry.id).inserted { papers.append(entry) }
        }
        return (printerName, papers)
    }
}
