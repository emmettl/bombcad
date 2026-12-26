import Observation
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
    /// An open project, for SwiftUI's macOS 27 document handling (`Document`): it reads the package
    /// into a `ProjectDocument` off the main thread and writes it back in the background, carrying
    /// over the files that have not changed. The package's format is `ProjectDocument`'s, as before,
    /// so projects pass unchanged between this and BombCAD 0.10.0.
    ///
    /// A save takes a snapshot of `project` on the main actor and hands it to the writer, which
    /// builds the whole new package in memory, carrying over unchanged files from `previous`, before
    /// it returns: whatever it throws, it throws before anything is written. It never changes
    /// `previous` in place. Writing the package to disk is SwiftUI's coordinated save. An atomic write
    /// of the package onto a full disk fails and leaves the old package whole (checked on the Studio,
    /// 25 December 2026); SwiftUI's own save path was not exercised.
    @Observable
    final class ProjectFile: Document {
        static let readableContentTypes: [UTType] = [.bombCADProject]
        static let writableContentTypes: [UTType] = [.bombCADProject]

        /// The project as its window has it; set through `edit(_:)` so that the window knows it
        /// has changes to save.
        var project: ProjectDocument
        /// Where the project lies on disk, among other things; its `fileURL` is nil until saved. Nil
        /// for a project made in a window and handed to `newDocument` (New District, an imported
        /// layout): SwiftUI's configuration cannot be made outside `DocumentGroup`, so such a window
        /// reads where it was saved from its environment's `documentConfiguration`.
        let configuration: URLDocumentConfiguration?
        /// The window's undo manager, where each edit is registered: SwiftUI saves a document of
        /// this kind, and asks before closing it, only for changes registered there.
        @ObservationIgnored weak var undoManager: UndoManager?

        @MainActor
        init(configuration: URLDocumentConfiguration, project: ProjectDocument = .newProject()) {
            self.configuration = configuration
            self.project = project
        }

        /// A project made in a window, for `newDocument`: not yet anywhere on disk.
        nonisolated init(project: ProjectDocument) {
            self.configuration = nil
            self.project = project
        }

        func reader(
            configuration: sending ReadConfiguration
        ) -> sending FileWrapperDocumentReader<ProjectDocument> {
            FileWrapperDocumentReader(configuration) { package in
                try ProjectDocument(fileWrapper: package)
            }
        }

        /// The project read from disk, on opening or on File ▸ Revert To; not an edit.
        @MainActor
        func apply(snapshot: sending ProjectDocument, previous: sending ProjectDocument?) async throws {
            project = snapshot
        }

        func writer(
            configuration: sending WriteConfiguration
        ) -> sending FileWrapperDocumentWriter<ProjectDocument> {
            FileWrapperDocumentWriter(configuration) { project, previous in
                try project.packageWrapper(existing: previous)
            }
        }

        @MainActor
        func snapshot(contentType: UTType) async throws -> sending ProjectDocument { project }

        /// The window's edit: `next` becomes the project, and undoing it puts back the one before,
        /// as a FileDocument's binding did. BombCAD's own Edit ▸ Undo is the model's
        /// (`SimulationCommands`), so these undo actions are there for the window's edited state;
        /// File ▸ Revert To and the system's undo reach them.
        @MainActor
        func edit(_ next: ProjectDocument) {
            let before = project
            guard next != before else { return }
            project = next
            undoManager?.registerUndo(withTarget: self) { file in file.edit(before) }
        }
    }

    /// A project window: the editor, given the open file's project as a binding whose every change
    /// is an edit of the file.
    struct ProjectWindow: View {
        let file: ProjectFile
        @Environment(\.undoManager) private var undoManager
        @Environment(\.documentConfiguration) private var documentConfiguration

        var body: some View {
            ProjectEditor(
                document: Binding(get: { file.project }, set: { file.edit($0) }),
                fileURL: file.configuration?.fileURL ?? documentConfiguration?.fileURL
            )
            .onAppear { file.undoManager = undoManager }
            .onChange(of: undoManager) { _, manager in file.undoManager = manager }
        }
    }
#endif
