import BlastModel
import Foundation
import Testing

/// A save carries a file over from the package on disk only when the bytes match exactly.
@Suite("Project package carry-over")
struct PackageCarryOverTests {
    @Test func sameBytesAreCarriedOver() {
        let data = Data("{\"a\":1}".utf8)
        #expect(PackageCarryOver.isUnchanged(data, previousSize: data.count, previous: { data }))
        // A size the file system did not give is no reason to refuse.
        #expect(PackageCarryOver.isUnchanged(data, previousSize: nil, previous: { data }))
        #expect(PackageCarryOver.isUnchanged(Data(), previousSize: 0, previous: { Data() }))
    }

    @Test func aDifferentSizeIsNeverReadBack() {
        var read = false
        let changed = PackageCarryOver.isUnchanged(
            Data("{\"a\":10}".utf8), previousSize: 7,
            previous: {
                read = true
                return nil
            })
        #expect(!changed)
        #expect(!read)
    }

    /// The case that would lose work if a save trusted what the document was opened with: the file
    /// on disk was saved since with other bytes of the same length.
    @Test func sameSizeOtherBytesAreWritten() {
        let opened = Data("{\"a\":1}".utf8)
        let onDisk = Data("{\"a\":2}".utf8)
        #expect(!PackageCarryOver.isUnchanged(opened, previousSize: onDisk.count, previous: { onDisk }))
    }

    @Test func anUnreadableFileIsWritten() {
        let data = Data("x".utf8)
        #expect(!PackageCarryOver.isUnchanged(data, previousSize: 1, previous: { nil }))
    }
}
