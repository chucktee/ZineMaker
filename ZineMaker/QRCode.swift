import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

enum QRCode {
    private static var cache: [String: [[Bool]]] = [:]

    /// Module matrix (true = dark), top row first. Includes the generator's quiet zone.
    static func modules(for text: String) -> [[Bool]] {
        guard !text.isEmpty else { return [] }
        if let cached = cache[text] { return cached }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return [] }
        let extent = output.extent.integral
        let n = Int(extent.width)
        guard n > 0,
              let cg = CIContext().createCGImage(output, from: extent),
              let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8,
                                  bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        ctx.interpolationQuality = .none
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let raw = ctx.data else { return [] }
        let pixels = raw.bindMemory(to: UInt8.self, capacity: n * n)

        var rows: [[Bool]] = []
        rows.reserveCapacity(n)
        for y in 0..<n {
            rows.append((0..<n).map { x in pixels[y * n + x] < 128 })
        }
        cache[text] = rows
        return rows
    }
}

/// Draws the modules as vector rectangles so the code stays sharp at any print size.
struct QRShape: Shape {
    let modules: [[Bool]]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let n = modules.count
        guard n > 0 else { return path }
        let step = min(rect.width, rect.height) / CGFloat(n)
        for (y, row) in modules.enumerated() {
            var x = 0
            while x < row.count {
                guard row[x] else { x += 1; continue }
                var end = x
                while end + 1 < row.count, row[end + 1] { end += 1 }
                // Slight overlap hides hairline seams between neighbouring modules.
                path.addRect(CGRect(x: rect.minX + CGFloat(x) * step,
                                    y: rect.minY + CGFloat(y) * step,
                                    width: CGFloat(end - x + 1) * step + 0.02,
                                    height: step + 0.02))
                x = end + 1
            }
        }
        return path
    }
}

struct QRCodeView: View {
    let text: String
    let size: CGFloat

    var body: some View {
        let modules = QRCode.modules(for: text)
        ZStack {
            Color.white
            if modules.isEmpty {
                Image(systemName: "qrcode")
                    .font(.system(size: size * 0.5))
                    .foregroundStyle(.gray)
            } else {
                QRShape(modules: modules)
                    .fill(Color.black)
                    .padding(size * 0.05)
            }
        }
        .frame(width: size, height: size)
    }
}
