import Foundation
import Darwin

/// Serializes mutations of one vault, including first-key creation. Never unlink
/// an active lock file: another writer might otherwise open a different inode.
public struct ExclusiveVaultLock {
    private let directory: URL
    public init(directory: URL) { self.directory = directory }

    public func withLock(_ body: () throws -> Void) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let path = directory.appendingPathComponent("history.v1.lock").path
        let fd = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw VaultFailure.io }
        defer { _ = close(fd) }
        var state = stat()
        guard fstat(fd, &state) == 0,
              state.st_mode & S_IFMT == S_IFREG,
              state.st_uid == geteuid(), state.st_nlink == 1,
              state.st_mode & 0o077 == 0 else { throw VaultFailure.io }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { throw VaultFailure.writerBusy }
            throw VaultFailure.io
        }
        defer { _ = flock(fd, LOCK_UN) }
        try body()
    }
}
