import Foundation

struct TabSnap: Codable {
    var dir: String
    var claude: Bool
    var title: String
}

struct WindowSnap: Codable {
    var id: String
    var tabs: [TabSnap]
}

struct Snapshot: Codable {
    var bootTime: Int
    var takenAt: Date
    var windows: [WindowSnap]
}

/// Seconds-since-epoch the machine last booted. Snapshots taken during a
/// previous boot are the ones eligible for restore.
func currentBootTime() -> Int {
    var tv = timeval()
    var size = MemoryLayout<timeval>.size
    var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
    guard sysctl(&mib, 2, &tv, &size, nil, 0) == 0 else { return 0 }
    return tv.tv_sec
}

final class SnapshotStore {
    private let dir: URL
    private let file: URL

    init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GhosttyManager", isDirectory: true)
        file = dir.appendingPathComponent("snapshot.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    func save(_ snapshot: Snapshot) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
