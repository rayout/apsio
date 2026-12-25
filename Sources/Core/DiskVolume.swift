import Foundation
import Darwin

/// A point-in-time view of a local mount. Only the opaque selection key can
/// reach home.json or boards.json. A key from disk is never used as a URL.
struct DiskVolume: Identifiable, Equatable, Sendable {
    let id: String
    let url: URL
    let mountToken: UInt64
    let name: String
    let available: Int64?
    let total: Int64?
    let external: Bool
    let removable: Bool

    var canEject: Bool {
        external && removable && url.isFileURL && url.deletingLastPathComponent().path == "/Volumes"
    }

    var fractionFree: Double? {
        guard let available, available >= 0, let total, total > 0 else { return nil }
        return min(1, Double(available) / Double(total))
    }

    static func selected(in volumes: [Self], preference: String?) -> Self? {
        if let preference { return volumes.first { $0.id == preference } }
        return volumes.first(where: \.external) ?? volumes.first { $0.id == "startup" } ?? volumes.first
    }

    /// Ask the kernel for cached mount records first. This avoids traversing
    /// directories or trying to contact offline file servers.
    static func mounted() -> [Self] {
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&buffer, MNT_NOWAIT)
        guard let buffer else { return [] }
        defer { free(buffer) }
        var volumes: [Self] = []
        for i in 0..<Int(count) {
            var mount = buffer[i]
            guard mount.f_flags & UInt32(MNT_LOCAL) != 0 else { continue }
            let path = withUnsafeBytes(of: &mount.f_mntonname) { bytes in
                String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            }
            let url = URL(fileURLWithPath: path, isDirectory: true)
            guard path == "/" || (url.deletingLastPathComponent().path == "/Volumes" &&
                                  mount.f_flags & UInt32(MNT_DONTBROWSE) == 0) else { continue }
            let token = UInt64(UInt32(bitPattern: mount.f_fsid.val.0)) << 32 |
                        UInt64(UInt32(bitPattern: mount.f_fsid.val.1))
            if let volume = inspect(url, token: token) { volumes.append(volume) }
        }
        return volumes.sorted {
            if ($0.url.path == "/") != ($1.url.path == "/") { return $0.url.path == "/" }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    static func inspect(_ url: URL, token: UInt64) -> Self? {
        let keys: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeUUIDStringKey,
            .volumeIsLocalKey, .volumeIsInternalKey, .volumeIsRemovableKey, .volumeIsEjectableKey,
            .volumeTotalCapacityKey, .volumeAvailableCapacityKey]
        guard let values = try? url.resourceValues(forKeys: keys), values.volumeIsLocal == true else { return nil }
        let startup = url.path == "/"
        let id = startup ? "startup" : (values.volumeUUIDString ?? "mount-\(token)")
        return Self(id: id, url: url, mountToken: token,
                    name: values.volumeLocalizedName ?? url.lastPathComponent,
                    available: values.volumeAvailableCapacity.map { Int64($0) },
                    total: values.volumeTotalCapacity.map { Int64($0) },
                    external: !startup && values.volumeIsInternal == false,
                    removable: values.volumeIsEjectable == true || values.volumeIsRemovable == true)
    }
}

/// Volume queries and eject requests can block. Serialize them away from the UI.
actor DiskService {
    typealias List = @Sendable () -> [DiskVolume]
    private let list: List
    private let unmount: @Sendable (URL) throws -> Void

    init(list: @escaping List, unmount: @escaping @Sendable (URL) throws -> Void) {
        self.list = list
        self.unmount = unmount
    }

    func snapshot() -> [DiskVolume] { list() }

    // A drive can disappear or be replaced while its menu or confirmation is open.
    func current(_ target: DiskVolume) -> DiskVolume? {
        list().first { $0.id == target.id && $0.mountToken == target.mountToken && $0.url == target.url }
    }

    func eject(_ target: DiskVolume) throws {
        guard target.canEject, let volume = current(target), volume.canEject else { throw Issue(.diskUnavailable) }
        do { try unmount(volume.url) }
        catch { throw Issue(.diskEjectFailed) }
    }
}
