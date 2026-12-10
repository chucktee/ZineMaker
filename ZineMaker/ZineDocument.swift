import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let zine = UTType(exportedAs: "local.zinemaker.zine")
}

/// A .zine file is a package: `zine.json` plus an `images` folder.
struct ZineDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zine] }

    var zine = ZineData()

    init() {}

    init(configuration: ReadConfiguration) throws {
        let root = configuration.file
        guard root.isDirectory,
              let json = root.fileWrappers?["zine.json"]?.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard json.count <= Limits.maxJSONBytes else { throw CocoaError(.fileReadTooLarge) }
        // Decoding also clamps every value to a sane range (see Limits.swift).
        zine = try JSONDecoder().decode(ZineData.self, from: json)

        // Only photos the layout uses are loaded, and each is checked before it is kept.
        let wanted = zine.referencedImageIDs
        for (name, wrapper) in root.fileWrappers?["images"]?.fileWrappers ?? [:] {
            let stem = (name as NSString).deletingPathExtension
            guard let id = UUID(uuidString: stem), wanted.contains(id), wrapper.isRegularFile else { continue }
            if let size = wrapper.fileAttributes[FileAttributeKey.size.rawValue] as? NSNumber,
               size.intValue > Limits.maxImageBytes { continue }
            if let data = wrapper.regularFileContents, let safe = ImageStore.vetted(data) {
                ImageStore.shared.register(safe, id: id)
            }
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let json = try encoder.encode(zine)

        var images: [String: FileWrapper] = [:]
        for id in zine.referencedImageIDs {
            guard let data = ImageStore.shared.data(for: id) else { continue }
            let ext = data.first == 0x89 ? "png" : "jpg"
            images["\(id.uuidString).\(ext)"] = FileWrapper(regularFileWithContents: data)
        }
        return FileWrapper(directoryWithFileWrappers: [
            "zine.json": FileWrapper(regularFileWithContents: json),
            "images": FileWrapper(directoryWithFileWrappers: images),
        ])
    }
}
