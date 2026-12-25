import AppKit
import AVFoundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Converts tray files with built-in macOS frameworks (no external tools):
/// images ↔ PNG/JPEG/HEIC/TIFF/PDF, PDF → PNG pages/text, video → MP4/MOV/M4A audio,
/// documents (TXT, RTF, HTML, DOC/DOCX, ODT) → PDF/TXT/RTF/DOCX/HTML.
enum ConversionFormat: String, CaseIterable, Identifiable {
    case png, jpeg, heic, tiff, pdf, txt, rtf, docx, html, mp4, mov, m4a

    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .tiff: "TIFF"
        case .pdf: "PDF"
        case .txt: "Plain Text"
        case .rtf: "Rich Text (RTF)"
        case .docx: "Word (DOCX)"
        case .html: "Web Page (HTML)"
        case .mp4: "MP4 Video"
        case .mov: "QuickTime Movie"
        case .m4a: "Audio Only (M4A)"
        }
    }

    var fileExtension: String { self == .jpeg ? "jpg" : rawValue }
}

enum FileConverter {
    enum Failure: LocalizedError {
        case unsupported, unreadable, exportFailed(String)
        var errorDescription: String? {
            switch self {
            case .unsupported: "This conversion isn't supported"
            case .unreadable: "Couldn't read the file"
            case .exportFailed(let message): message
            }
        }
    }

    private enum Kind {
        case image, pdf, movie, audio, document
    }

    private static func kind(of url: URL) -> Kind? {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .movie }
        if type.conforms(to: .audio) { return .audio }
        let documentTypes: [UTType] = [.plainText, .rtf, .rtfd, .html, UTType("org.openxmlformats.wordprocessingml.document"), UTType("com.microsoft.word.doc"), UTType("org.oasis-open.opendocument.text")].compactMap { $0 }
        if documentTypes.contains(where: { type.conforms(to: $0) }) { return .document }
        return nil
    }

    /// Formats this file can be converted to (excluding its own).
    static func targets(for url: URL) -> [ConversionFormat] {
        let own = url.pathExtension.lowercased()
        let formats: [ConversionFormat]
        switch kind(of: url) {
        case .image: formats = [.png, .jpeg, .heic, .tiff, .pdf]
        case .pdf: formats = [.png, .txt]
        case .movie: formats = [.mp4, .mov, .m4a]
        case .audio: formats = [.m4a]
        case .document: formats = [.pdf, .txt, .rtf, .docx, .html]
        case nil: formats = []
        }
        return formats.filter { $0.fileExtension != own && !(own == "jpeg" && $0 == .jpeg) && !(own == "text" && $0 == .txt) }
    }

    /// Writes the converted file(s) into `directory` and returns them.
    @MainActor
    static func convert(_ url: URL, to format: ConversionFormat, in directory: URL) async throws -> [URL] {
        let base = url.deletingPathExtension().lastPathComponent
        let output = directory.appendingPathComponent(base).appendingPathExtension(format.fileExtension)
        switch kind(of: url) {
        case .image:
            if format == .pdf {
                try await detached { try imageToPDF(url, output) }
            } else {
                try await detached { try convertImage(url, to: format, output) }
            }
            return [output]
        case .pdf:
            if format == .txt {
                try await detached {
                    guard let document = PDFDocument(url: url) else { throw Failure.unreadable }
                    try (document.string ?? "").write(to: output, atomically: true, encoding: .utf8)
                }
                return [output]
            }
            return try await detached { try pdfToPNGs(url, base: base, directory) }
        case .movie, .audio:
            try await exportMedia(url, to: format, output)
            return [output]
        case .document:
            try convertDocument(url, to: format, output)
            return [output]
        case nil:
            throw Failure.unsupported
        }
    }

    private static func detached<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated, operation: work).value
    }

    // MARK: Images

    private static func convertImage(_ input: URL, to format: ConversionFormat, _ output: URL) throws {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.unreadable }
        let type: UTType = switch format {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        default: throw Failure.unsupported
        }
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil) else {
            throw Failure.exportFailed("\(format.title) isn't supported on this Mac")
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        if let orientation = properties[kCGImagePropertyOrientation] { options[kCGImagePropertyOrientation] = orientation }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.exportFailed("Couldn't write \(format.title)") }
    }

    private static func imageToPDF(_ input: URL, _ output: URL) throws {
        guard let image = NSImage(contentsOf: input), let page = PDFPage(image: image) else { throw Failure.unreadable }
        let document = PDFDocument()
        document.insert(page, at: 0)
        guard document.write(to: output) else { throw Failure.exportFailed("Couldn't write PDF") }
    }

    private static func pdfToPNGs(_ input: URL, base: String, _ directory: URL) throws -> [URL] {
        guard let document = PDFDocument(url: input), document.pageCount > 0 else { throw Failure.unreadable }
        var outputs: [URL] = []
        let count = min(document.pageCount, 50)
        for index in 0..<count {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2
            let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
            let image = page.thumbnail(of: size, for: .mediaBox)
            guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { continue }
            let name = count == 1 ? base : "\(base) – page \(index + 1)"
            let url = directory.appendingPathComponent(name).appendingPathExtension("png")
            try png.write(to: url)
            outputs.append(url)
        }
        guard !outputs.isEmpty else { throw Failure.exportFailed("Couldn't render the PDF") }
        return outputs
    }

    // MARK: Video and audio

    @MainActor
    private static func exportMedia(_ input: URL, to format: ConversionFormat, _ output: URL) async throws {
        let asset = AVURLAsset(url: input)
        let (preset, type): (String, AVFileType) = switch format {
        case .mp4: (AVAssetExportPresetHighestQuality, .mp4)
        case .mov: (AVAssetExportPresetHighestQuality, .mov)
        case .m4a: (AVAssetExportPresetAppleM4A, .m4a)
        default: throw Failure.unsupported
        }
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw Failure.exportFailed("Can't convert this file")
        }
        session.outputURL = output
        session.outputFileType = type
        session.shouldOptimizeForNetworkUse = format == .mp4
        let box = SessionBox(session)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            box.session.exportAsynchronously { continuation.resume() }
        }
        guard session.status == .completed else {
            throw Failure.exportFailed(session.error?.localizedDescription ?? "Conversion failed")
        }
    }

    private final class SessionBox: @unchecked Sendable {
        let session: AVAssetExportSession
        init(_ session: AVAssetExportSession) { self.session = session }
    }

    // MARK: Documents

    @MainActor
    private static func convertDocument(_ input: URL, to format: ConversionFormat, _ output: URL) throws {
        let text: NSAttributedString
        do {
            text = try NSAttributedString(url: input, options: [:], documentAttributes: nil)
        } catch {
            throw Failure.unreadable
        }
        let range = NSRange(location: 0, length: text.length)
        switch format {
        case .txt:
            try text.string.write(to: output, atomically: true, encoding: .utf8)
        case .rtf:
            let data = try text.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            try data.write(to: output)
        case .docx:
            let data = try text.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
            try data.write(to: output)
        case .html:
            let data = try text.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.html])
            try data.write(to: output)
        case .pdf:
            try printToPDF(text, output)
        default:
            throw Failure.unsupported
        }
    }

    /// Lays the text out on US Letter / A4 pages (from the system's paper size) and saves a PDF.
    @MainActor
    private static func printToPDF(_ text: NSAttributedString, _ output: URL) throws {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = output
        info.topMargin = 54
        info.bottomMargin = 54
        info.leftMargin = 54
        info.rightMargin = 54
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.textStorage?.setAttributedString(text)
        view.sizeToFit()
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        guard operation.run(), FileManager.default.fileExists(atPath: output.path) else {
            throw Failure.exportFailed("Couldn't make the PDF")
        }
    }
}
