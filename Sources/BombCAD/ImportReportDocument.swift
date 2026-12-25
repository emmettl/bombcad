import SwiftUI
import UniformTypeIdentifiers

/// An import's repair report saved as plain text, through `fileExporter(isPresented:item:…)`
/// (FileDocument is deprecated from macOS 27).
struct ImportReportDocument: Transferable, Sendable {
    var text: String
    init(text: String = "") { self.text = text }
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { Data($0.text.utf8) }
    }
}
