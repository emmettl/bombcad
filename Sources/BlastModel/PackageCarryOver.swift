import Foundation

/// Whether a file in a saved project package can be carried over to the next save as it lies on
/// disk, rather than written again: only when its bytes are the very bytes the save would write.
///
/// A save compares each file it is about to write with the one in the package as last read or
/// written (SwiftUI's `previous` file wrapper). The size, which the file system already knows, is
/// checked first, so a file that changed length is never read back; a file of the same size is
/// read and compared in full. Nothing is assumed from what the document held when it was opened,
/// because a later save, or a save that failed, can have left the package different from that.
public enum PackageCarryOver {
    /// True when the file on disk holds exactly `new`. `previousSize` is its size in bytes if
    /// known; `previous` reads its contents, nil where it cannot be read (gone, or unreadable).
    public static func isUnchanged(_ new: Data, previousSize: Int?, previous: () -> Data?) -> Bool {
        if let previousSize, previousSize != new.count { return false }
        guard let old = previous() else { return false }
        return old == new
    }
}
