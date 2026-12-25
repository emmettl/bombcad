import BlastCore
import Foundation
import Testing

@testable import BombCAD

/// A save carries over the package's files that are byte for byte as the save would write them,
/// writes the rest, and the package it makes is the one BombCAD 0.10.0 wrote and reads.
@Suite("Carrying unchanged files over on save", .hangLimit)
struct ProjectSaveCarryOverTests {
    private func written(_ wrapper: FileWrapper) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "carry-\(UUID().uuidString).bombcad")
        try wrapper.write(to: url, options: [], originalContentsURL: nil)
        return url
    }

    /// Every regular file in the package under `url`, by its path in the package.
    private func files(_ url: URL) throws -> [String: Data] {
        var found: [String: Data] = [:]
        let root = url.resolvingSymlinksInPath().path
        let all = try #require(FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil))
        for case let file as URL in all
        where (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            let path = file.resolvingSymlinksInPath().path
            found[String(path.dropFirst(root.count + 1))] = try Data(contentsOf: file)
        }
        return found
    }

    @Test func anUnchangedSaveCarriesEveryFileOverAndWritesTheSameBytes() throws {
        let document = try ProjectDocument(archive: ProjectDocument().makeArchive())
        let first = try written(document.packageWrapper(existing: nil))
        defer { try? FileManager.default.removeItem(at: first) }
        let previous = try FileWrapper(url: first)

        let next = try document.packageWrapper(existing: previous)
        for (name, child) in try #require(next.fileWrappers) where child.isRegularFile {
            #expect(child === previous.fileWrappers?[name], "\(name) was not carried over")
        }
        // The same bytes as a save from nothing, which is what 0.10.0 wrote.
        let second = try written(next)
        defer { try? FileManager.default.removeItem(at: second) }
        #expect(try files(second) == files(first))
        #expect(
            try ProjectDocument(fileWrapper: FileWrapper(url: second))
                == ProjectDocument(fileWrapper: previous))
    }

    @Test func aChangedFileIsWrittenAndTheRestCarriedOver() throws {
        var document = try ProjectDocument(archive: ProjectDocument().makeArchive())
        let first = try written(document.packageWrapper(existing: nil))
        defer { try? FileManager.default.removeItem(at: first) }
        let previous = try FileWrapper(url: first)

        document.scenario.name += " (edited)"
        let next = try document.packageWrapper(existing: previous)
        let children = try #require(next.fileWrappers)
        #expect(children["scene.json"] !== previous.fileWrappers?["scene.json"])
        #expect(children["settings.json"] === previous.fileWrappers?["settings.json"])
        let second = try written(next)
        defer { try? FileManager.default.removeItem(at: second) }
        let reopened = try ProjectDocument(fileWrapper: FileWrapper(url: second))
        #expect(reopened.scenario.name == document.scenario.name)
        let fresh = try written(document.packageWrapper(existing: nil))
        defer { try? FileManager.default.removeItem(at: fresh) }
        #expect(try files(second) == files(fresh))
    }

    /// The package on disk is not what the document was opened from (saved since, say): a file of
    /// the same length with other bytes is written again, never trusted.
    @Test func aFileChangedOnDiskAtTheSameLengthIsWrittenAgain() throws {
        let document = try ProjectDocument(archive: ProjectDocument().makeArchive())
        let first = try written(document.packageWrapper(existing: nil))
        defer { try? FileManager.default.removeItem(at: first) }
        let settings = first.appending(path: "settings.json")
        var bytes = try Data(contentsOf: settings)
        let index = try #require(bytes.firstIndex(of: UInt8(ascii: " ")))
        bytes[index] = UInt8(ascii: "\t")
        try bytes.write(to: settings)
        let previous = try FileWrapper(url: first)

        let next = try document.packageWrapper(existing: previous)
        #expect(next.fileWrappers?["settings.json"] !== previous.fileWrappers?["settings.json"])
        let fresh = try document.packageWrapper(existing: nil)
        #expect(
            next.fileWrappers?["settings.json"]?.regularFileContents
                == fresh.fileWrappers?["settings.json"]?.regularFileContents)
    }

    /// A save that fails does so before anything is written: the package on disk is untouched.
    @Test func aSaveThatFailsLeavesThePackageAsItWas() throws {
        var document = try ProjectDocument(archive: ProjectDocument().makeArchive())
        let first = try written(document.packageWrapper(existing: nil))
        defer { try? FileManager.default.removeItem(at: first) }
        let before = try files(first)
        document.runSettings = nil
        #expect(throws: (any Error).self) { try document.packageWrapper(existing: FileWrapper(url: first)) }
        #expect(try files(first) == before)
    }
}
