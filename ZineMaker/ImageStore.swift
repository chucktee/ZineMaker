import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers

/// Holds the encoded bytes and decoded images for every photo used by open documents.
/// Documents only store image IDs; the bytes are written into the .zine package on save.
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()

    private let lock = NSLock()
    private var datas: [UUID: Data] = [:]
    private var images: [UUID: NSImage] = [:]

    func register(_ data: Data, id: UUID) {
        lock.lock()
        datas[id] = data
        lock.unlock()
    }

    func add(_ data: Data) -> UUID {
        let id = UUID()
        register(data, id: id)
        return id
    }

    func data(for id: UUID) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return datas[id]
    }

    /// Decoded image whose `size` is its pixel size.
    func image(for id: UUID) -> NSImage? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = images[id] { return cached }
        guard let data = datas[id], let image = NSImage(data: data) else { return nil }
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            image.size = CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        images[id] = image
        return image
    }

    // MARK: Tone

    private var lumas: [UUID: [Float]] = [:]
    private var toned: [UUID: (key: String, image: NSImage)] = [:]
    /// No working-space conversion: the curve is applied to the encoded values, the same
    /// values `lumaSamples` measures.
    private static let ciContext = CIContext(options: [.workingColorSpace: NSNull()])

    /// Brightness (0...1) of a small grid of pixels from the photo.
    func lumaSamples(for id: UUID) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        if let cached = lumas[id] { return cached }
        var result: [Float] = []
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 48,
        ]
        if let data = datas[id],
           let source = CGImageSourceCreateWithData(data as CFData, nil),
           let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
           let space = CGColorSpace(name: CGColorSpace.sRGB),
           let ctx = CGContext(data: nil, width: thumb.width, height: thumb.height,
                               bitsPerComponent: 8, bytesPerRow: thumb.width * 4, space: space,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: thumb.width, height: thumb.height))
            ctx.draw(thumb, in: CGRect(x: 0, y: 0, width: thumb.width, height: thumb.height))
            if let raw = ctx.data {
                let count = thumb.width * thumb.height
                let px = raw.bindMemory(to: UInt8.self, capacity: count * 4)
                result.reserveCapacity(count)
                for i in 0..<count {
                    let r = Float(px[i * 4]), g = Float(px[i * 4 + 1]), b = Float(px[i * 4 + 2])
                    result.append((0.2126 * r + 0.7152 * g + 0.0722 * b) / 255)
                }
            }
        }
        lumas[id] = result
        return result
    }

    /// The photo with a tone curve applied (output = input ^ power). power 1 = unchanged.
    func image(for id: UUID, power: Double, fullResolution: Bool) -> NSImage? {
        let quantized = (power / 0.02).rounded() * 0.02
        guard abs(quantized - 1) > 0.001 else { return image(for: id) }
        let key = "\(quantized)"

        lock.lock()
        if !fullResolution, let cached = toned[id], cached.key == key {
            lock.unlock()
            return cached.image
        }
        let data = datas[id]
        lock.unlock()

        guard let data, var input = CIImage(data: data) else { return image(for: id) }
        let longest = max(input.extent.width, input.extent.height)
        if !fullResolution, longest > 1600 {
            let scale = 1600 / longest
            input = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let filter = CIFilter.gammaAdjust()
        filter.inputImage = input
        filter.power = Float(quantized)
        let bounds = CGRect(x: 0, y: 0, width: floor(input.extent.width), height: floor(input.extent.height))
        guard let output = filter.outputImage,
              let cg = Self.ciContext.createCGImage(output, from: bounds) else { return image(for: id) }
        let result = NSImage(cgImage: cg, size: CGSize(width: cg.width, height: cg.height))
        if !fullResolution {
            lock.lock()
            toned[id] = (key, result)
            lock.unlock()
        }
        return result
    }

    // MARK: Importing

    /// Longest edge kept on import. A two-page spread on Letter is 5.5" wide, so this is
    /// still well over 500 dpi.
    private static let maxPixels = 3000

    static func normalized(url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return normalized(source)
    }

    static func normalized(data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return normalized(source)
    }

    /// Bakes in the EXIF orientation, caps the size and re-encodes as JPEG (PNG if transparent).
    private static func normalized(_ source: CGImageSource) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let opaque: [CGImageAlphaInfo] = [.none, .noneSkipFirst, .noneSkipLast]
        let type: UTType = opaque.contains(cg.alphaInfo) ? .jpeg : .png
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else {
            return nil
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}

enum ImageImport {
    /// Shows an open panel and returns the IDs of the chosen images, in order.
    @MainActor
    static func chooseFiles(multiple: Bool) -> [UUID] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = multiple
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return [] }
        return panel.urls.compactMap { url in
            ImageStore.normalized(url: url).map { ImageStore.shared.add($0) }
        }
    }

    /// Loads dropped files / images, keeping their order. Calls back on the main queue.
    static func load(providers: [NSItemProvider], completion: @escaping ([UUID]) -> Void) {
        var results = [UUID?](repeating: nil, count: providers.count)
        let lock = NSLock()
        let group = DispatchGroup()

        func store(_ data: Data?, at index: Int) {
            guard let data else { return }
            let id = ImageStore.shared.add(data)
            lock.lock()
            results[index] = id
            lock.unlock()
        }

        for (i, provider) in providers.enumerated() {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    store(url.flatMap { ImageStore.normalized(url: $0) }, at: i)
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                group.enter()
                _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    store(data.flatMap { ImageStore.normalized(data: $0) }, at: i)
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            completion(results.compactMap { $0 })
        }
    }
}
