import Foundation
import ImageIO

/// Bounds applied to a document as it is opened, so a damaged or deliberately crafted
/// .zine cannot make the app hang or run out of memory. Every range is at least as wide
/// as what the app's own controls can produce, so documents it saved are unchanged.
enum Limits {
    /// zine.json for a full 16-page zine is a few tens of kilobytes.
    static let maxJSONBytes = 2 * 1024 * 1024
    /// A stored photo is at most 3000 px on its long edge; this is far above any real one.
    static let maxImageBytes = 60 * 1024 * 1024
    /// Images claiming more pixels than this are refused without being decoded.
    static let maxImagePixels = 200_000_000
    static let maxOverlaysPerPanel = 40
    static let maxTextLength = 4000
    static let maxFontNameLength = 200

    static func clamp(_ value: Double, _ range: ClosedRange<Double>, default fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

extension RGBA {
    mutating func sanitize() {
        r = Limits.clamp(r, 0...1, default: 0)
        g = Limits.clamp(g, 0...1, default: 0)
        b = Limits.clamp(b, 0...1, default: 0)
        a = Limits.clamp(a, 0...1, default: 1)
    }
}

extension ImageCell {
    mutating func sanitize() {
        zoom = Limits.clamp(zoom, 0.05...20, default: 1)
        offsetX = Limits.clamp(offsetX, -20...20, default: 0)
        offsetY = Limits.clamp(offsetY, -20...20, default: 0)
        rotation = Limits.clamp(rotation, -3600...3600, default: 0)
    }
}

extension Overlay {
    mutating func sanitize() {
        if text.count > Limits.maxTextLength { text = String(text.prefix(Limits.maxTextLength)) }
        if fontName.count > Limits.maxFontNameLength { fontName = "" }
        x = Limits.clamp(x, 0...1, default: 0.5)
        y = Limits.clamp(y, 0...1, default: 0.5)
        rotation = Limits.clamp(rotation, -3600...3600, default: 0)
        fontSize = Limits.clamp(fontSize, 2...500, default: 20)
        qrSize = Limits.clamp(qrSize, 8...1000, default: 72)
        color.sanitize()
    }
}

extension Panel {
    mutating func sanitize() {
        if cells.count > Panel.maxCells { cells.removeLast(cells.count - Panel.maxCells) }
        if overlays.count > Limits.maxOverlaysPerPanel {
            overlays.removeLast(overlays.count - Limits.maxOverlaysPerPanel)
        }
        columns = min(max(columns, 1), Panel.maxCells)
        margin = Limits.clamp(margin, 0...200, default: 12)
        gap = Limits.clamp(gap, 0...200, default: 6)
        background.sanitize()
        for i in cells.indices { cells[i].sanitize() }
        for i in overlays.indices { overlays[i].sanitize() }
    }
}

extension Slot {
    mutating func sanitize() {
        left.sanitize()
        right.sanitize()
        wide.sanitize()
    }
}

extension ZineData {
    mutating func sanitize() {
        // 1 inch to 200 inches a side covers every sheet and roll a printer reports.
        let side = 72.0...14_400.0
        if !paper.width.isFinite || !paper.height.isFinite
            || !side.contains(paper.width) || !side.contains(paper.height) {
            paper = .letter
        }
        if paper.name.count > 200 { paper.name = String(paper.name.prefix(200)) }
        if let id = paper.paperID, id.count > 200 { paper.paperID = nil }

        balance = Limits.clamp(balance, 0...1, default: 0)
        brightness = Limits.clamp(brightness, -1...1, default: 0)
        trimMM = Limits.clamp(trimMM, 0...25, default: 6)

        if slots.count > ZineFormat.maxSlots { slots.removeLast(slots.count - ZineFormat.maxSlots) }
        while slots.count < ZineFormat.maxSlots { slots.append(Slot()) }
        for i in slots.indices { slots[i].sanitize() }
    }
}

extension ImageStore {
    /// Checks image bytes from a document before they are kept. Returns nil for anything
    /// that is not a readable image of sane size; oversized photos are scaled down the
    /// same way imported ones are.
    static func vetted(_ data: Data) -> Data? {
        guard data.count <= Limits.maxImageBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0,
              width <= Limits.maxImagePixels / height
        else { return nil }
        if max(width, height) > maxPixels {
            return normalized(data: data)
        }
        return data
    }
}
