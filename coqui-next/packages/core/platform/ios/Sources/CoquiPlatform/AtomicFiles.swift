import Foundation

/// A failed system call, so that a full disk can be told apart.
struct PosixFailure: LocalizedError {
    let code: Int32
    var errorDescription: String? { String(cString: strerror(code)) }
}

private let sequenceLock = NSLock()
private var temporarySequence = 0

func makeTemporaryURL(for target: URL, hidden: Bool = false) -> URL {
    sequenceLock.lock()
    temporarySequence += 1
    let sequence = temporarySequence
    sequenceLock.unlock()
    let milliseconds = Int(Date().timeIntervalSince1970 * 1000)
    let prefix = hidden ? "." : ""
    return target.deletingLastPathComponent().appendingPathComponent(
        "\(prefix)\(target.lastPathComponent).\(milliseconds)-\(sequence).tmp")
}

/// Writes `data` to a temporary file beside `target`, flushes it to disk and renames it
/// over `target`, so a failure leaves the earlier file as it was.
/// Only called from plugin methods, which Capacitor runs on one serial queue.
func writeAtomically(
    _ data: Data,
    to target: URL,
    hiddenTemporary: Bool = false,
    temporary: URL? = nil
) throws {
    let folder = target.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let temporary = temporary ?? makeTemporaryURL(for: target, hidden: hiddenTemporary)

    let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
    guard descriptor >= 0 else { throw PosixFailure(code: errno) }
    var renamed = false
    var isOpen = true
    defer {
        if isOpen { close(descriptor) }
        if !renamed { unlink(temporary.path) }
    }
    try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
        var offset = 0
        while offset < bytes.count {
            let written = write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
            if written < 0 {
                if errno == EINTR { continue }
                throw PosixFailure(code: errno)
            }
            offset += written
        }
    }
    guard fsync(descriptor) == 0 else { throw PosixFailure(code: errno) }
    isOpen = false
    guard close(descriptor) == 0 else { throw PosixFailure(code: errno) }
    guard rename(temporary.path, target.path) == 0 else { throw PosixFailure(code: errno) }
    renamed = true
}

/// The text of the file, or nil when there is none. Bytes that are not UTF-8 throw.
func readUtf8(_ file: URL) throws -> String? {
    guard FileManager.default.fileExists(atPath: file.path) else { return nil }
    let data = try Data(contentsOf: file)
    // `decoding` keeps a byte order mark; the comparison refuses bytes that are not UTF-8.
    let text = String(decoding: data, as: UTF8.self)
    guard Data(text.utf8) == data else { throw CocoaError(.fileReadInapplicableStringEncoding) }
    return text
}

/// Removes the file; a missing one is fine.
func deleteIfPresent(_ file: URL) throws {
    do {
        try FileManager.default.removeItem(at: file)
    } catch CocoaError.fileNoSuchFile {
        return
    }
}

func isStorageFull(_ error: Error) -> Bool {
    if let failure = error as? PosixFailure { return failure.code == ENOSPC }
    return (error as? CocoaError)?.code == .fileWriteOutOfSpace
}
