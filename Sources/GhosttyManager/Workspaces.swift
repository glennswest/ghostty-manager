import Foundation

// User-defined, hierarchical sets of correlated projects. Opening a group
// opens every project under it (recursively) — one window each — resuming
// claude by default. Config lives at:
//   ~/Library/Application Support/GhosttyManager/workspaces.json
// and is hand-editable; see the seeded default written on first run.

enum ClaudeMode: String {
    case resume   // "claude -c"
    case fresh    // "claude"
    case plain    // plain shell, no claude

    var input: String? {
        switch self {
        case .resume: return "claude -c"
        case .fresh: return "claude"
        case .plain: return nil
        }
    }

    /// Accepts "-c"/"resume", "fresh"/"new", "none"/"shell"/"false".
    static func parse(_ s: String?) -> ClaudeMode? {
        guard let s = s?.lowercased() else { return nil }
        switch s {
        case "-c", "resume", "continue", "true": return .resume
        case "fresh", "new": return .fresh
        case "none", "shell", "false", "no", "plain": return .plain
        default: return nil
        }
    }
}

struct ProjectRef {
    var name: String
    var path: String            // resolved absolute path
    var claude: ClaudeMode?     // per-project override
}

struct WorkspaceGroup {
    var name: String
    var projects: [ProjectRef]
    var subgroups: [WorkspaceGroup]
    var claude: ClaudeMode?
    var tiled: Bool?

    /// Every project under this group, recursively, de-duplicated by path,
    /// preserving order (this group's projects first, then subgroups').
    func allProjects() -> [ProjectRef] {
        var seen = Set<String>()
        var out: [ProjectRef] = []
        func walk(_ g: WorkspaceGroup) {
            for p in g.projects where !seen.contains(p.path) {
                seen.insert(p.path); out.append(p)
            }
            for sub in g.subgroups { walk(sub) }
        }
        walk(self)
        return out
    }
}

struct WorkspaceConfig {
    var groups: [WorkspaceGroup]
    var defaultClaude: ClaudeMode
    var defaultTiled: Bool
}

enum Workspaces {
    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GhosttyManager", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("workspaces.json")
    }

    private static func expand(_ path: String) -> String {
        (path as NSString).expandingTildeInPath
    }

    /// Load config, seeding a default file the first time.
    static func load() -> WorkspaceConfig {
        let url = fileURL
        if !FileManager.default.fileExists(atPath: url.path) {
            try? seedDefault().write(to: url, atomically: true, encoding: .utf8)
        }
        guard let data = try? Data(contentsOf: url),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            return WorkspaceConfig(groups: [], defaultClaude: .resume, defaultTiled: true)
        }

        let baseDir = expand((root["baseDir"] as? String) ?? "~/projects")
        let defaults = root["defaults"] as? [String: Any] ?? [:]
        let defClaude = ClaudeMode.parse(defaults["claude"] as? String) ?? .resume
        let defTiled = (defaults["layout"] as? String).map { $0.lowercased() != "none" } ?? true

        func resolvePath(name: String, explicit: String?) -> String {
            if let explicit, !explicit.isEmpty { return expand(explicit) }
            if name.hasPrefix("/") || name.hasPrefix("~") { return expand(name) }
            return (baseDir as NSString).appendingPathComponent(name)
        }

        func parseProject(_ any: Any) -> ProjectRef? {
            if let s = any as? String {
                return ProjectRef(name: (s as NSString).lastPathComponent,
                                  path: resolvePath(name: s, explicit: nil), claude: nil)
            }
            if let d = any as? [String: Any] {
                let name = (d["name"] as? String) ?? (d["path"] as? String).map { ($0 as NSString).lastPathComponent } ?? "?"
                return ProjectRef(name: name,
                                  path: resolvePath(name: (d["name"] as? String) ?? "", explicit: d["path"] as? String),
                                  claude: ClaudeMode.parse(d["claude"] as? String))
            }
            return nil
        }

        func parseGroup(_ d: [String: Any]) -> WorkspaceGroup {
            let name = (d["name"] as? String) ?? "Group"
            let projects = (d["projects"] as? [Any] ?? []).compactMap(parseProject)
            let subgroups = (d["groups"] as? [[String: Any]] ?? []).map(parseGroup)
            let claude = ClaudeMode.parse(d["claude"] as? String)
            let tiled = (d["layout"] as? String).map { $0.lowercased() != "none" }
            return WorkspaceGroup(name: name, projects: projects, subgroups: subgroups, claude: claude, tiled: tiled)
        }

        let groups = (root["groups"] as? [[String: Any]] ?? []).map(parseGroup)
        return WorkspaceConfig(groups: groups, defaultClaude: defClaude, defaultTiled: defTiled)
    }

    /// Seeded config, built from the user's stated correlations. Only the
    /// projects that exist under ~/projects are included so the first menu is
    /// clean; the file is meant to be edited.
    private static func seedDefault() -> String {
        return """
        {
          "baseDir": "~/projects",
          "defaults": { "claude": "-c", "layout": "tiled" },

          "//": "Hierarchical sets of correlated projects. Opening a group opens every project under it (recursively), one window each, resuming claude. A project is a folder name under baseDir, or an object {\\"name\\":\\"x\\",\\"path\\":\\"/abs/other-tree/x\\",\\"claude\\":\\"none|fresh|-c\\"} for other trees / overrides. Nest groups via \\"groups\\".",

          "groups": [
            {
              "name": "Storm",
              "projects": ["stormcos", "stormvisor-guest"],
              "groups": [
                { "name": "Block", "projects": ["stormblock", "stormblock-csi"] }
              ]
            },
            {
              "name": "Monitoring",
              "projects": ["ironprom", "cadvisor"]
            },
            {
              "name": "RustKube",
              "projects": ["rustkube", "rustkube-node"]
            },
            {
              "name": "Rspace",
              "projects": ["rspaced", "rspacefs", "rspacefs-csi", "rspace_registry"]
            }
          ]
        }
        """
    }
}
