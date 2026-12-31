import Foundation

/// Tells whether the app was updated or removed while this copy was running. An outdated helper has to quit:
/// the new app won't trust it, and its requests would otherwise keep the old copy alive.
struct InstalledCopy {
    private let path: String
    private let original: [Int]?

    init(path: String) {
        self.path = path
        original = Self.identity(path)
    }

    /// The program that is running now.
    static func current() -> InstalledCopy {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        proc_pidpath(getpid(), &buffer, UInt32(buffer.count))
        return InstalledCopy(path: String(cString: buffer))
    }

    var isOutdated: Bool { Self.identity(path) != original }

    private static func identity(_ path: String) -> [Int]? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return [Int(info.st_dev), Int(info.st_ino), info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec]
    }
}
