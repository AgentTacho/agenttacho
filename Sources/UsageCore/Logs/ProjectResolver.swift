import Foundation

/// The project a usage record belongs to: the git repository root of the
/// session's working directory, or that directory itself outside a
/// repository (spec 2026-10-14 project breakdown). Equality and hashing
/// use `rootPath` only: `kind` records how one resolver got there, and the
/// separate resolvers of the three harnesses may see one root differently
/// (their caches are of different ages), so rows must not split by kind
/// (spec 051 FR-005, FR-007).
public struct Project: Equatable, Hashable, Sendable {
    /// How the resolver arrived at a project (spec 051 FR-004, FR-005).
    public enum Kind: Sendable {
        /// A git root found on this Mac (`.git` folder or readable `.git`
        /// file, bare clones included); the only kind that is a match
        /// target for foreign working directories (spec 051 FR-005).
        case repository
        /// A directory without a repository, a fallback inside the home
        /// folder, or a missing directory whose absence the walk could not
        /// determine (its nearest existing folder denies search); never a
        /// match target (spec 051 FR-004, FR-005).
        case folder
        /// A working directory from another machine: missing here, no
        /// repository around it, outside the home folder, and the walk could
        /// tell that it is absent (spec 051 FR-004).
        case foreign
    }

    /// Standardized absolute path; the project's identity.
    public var rootPath: String
    /// Last path component of `rootPath` ("/" for the file system root).
    public var name: String
    /// Not part of `==` or `hash`: grouping stays by `rootPath` alone
    /// (spec 051 data-model.md `Project.kind`).
    public var kind: Kind

    /// A plain-folder project (spec 051 data-model.md: the default kind).
    public init(rootPath: String) {
        self.init(rootPath: rootPath, kind: .folder)
    }

    public init(rootPath: String, kind: Kind) {
        self.rootPath = rootPath
        self.name = (rootPath as NSString).lastPathComponent
        self.kind = kind
    }

    // By `rootPath` alone, see the type's comment.
    public static func == (lhs: Project, rhs: Project) -> Bool {
        lhs.rootPath == rhs.rootPath
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(rootPath)
    }
}

/// One fallback the project resolver took for a working directory, with the
/// level its summary line carries: a deleted directory is routine info, so
/// it stays out of the Log tab's problems view, while an unreadable or empty
/// `.git` file is a warning (design 2026-12-16, amended 2026-12-18).
public struct ProjectFallbackNote: Equatable, Sendable {
    /// "project fallback for <cwd>: <reason>"
    public var text: String
    public var level: LogLevel
    public init(text: String, level: LogLevel) {
        self.text = text
        self.level = level
    }
}

/// Maps a session's working directory to its `Project`. Results are cached
/// per `cwd` string, so each directory touches the file system once per
/// resolver lifetime. Not thread-safe; `LogIndex` owns one and calls it from
/// its sequential merge phase.
public final class ProjectResolver {
    private let fileManager: FileManager
    /// The user's home folder, standardized; a missing working directory
    /// inside it is a deleted local folder, never foreign (spec 051 FR-004).
    private let home: String
    private var cache: [String: Project] = [:]
    private var notes: [ProjectFallbackNote] = []
    /// File system walks performed so far (cache misses).
    public private(set) var lookups = 0

    /// `home` is the folder whose missing subfolders count as deleted local
    /// folders; the sources pass `paths.home.path` (spec 051 FR-004,
    /// research R2).
    public init(fileManager: FileManager = .default, home: String = NSHomeDirectory()) {
        self.fileManager = fileManager
        self.home = Self.comparable((home as NSString).standardizingPath)
    }

    /// nil for a missing or empty `cwd` (shown as "Unknown").
    public func project(forCwd cwd: String?) -> Project? {
        guard let cwd, !cwd.isEmpty else { return nil }
        if let cached = cache[cwd] { return cached }
        lookups += 1
        let project = resolve((cwd as NSString).standardizingPath)
        cache[cwd] = project
        return project
    }

    /// Returns and clears the fallback notes collected since the last call.
    public func drainNotes() -> [ProjectFallbackNote] {
        defer { notes = [] }
        return notes
    }

    private func resolve(_ cwd: String) -> Project {
        // A deleted directory (typically a removed worktree under
        // `<repo>/.claude/worktrees`) still belongs to the repository around
        // it, so the search starts at the nearest existing ancestor.
        var dir = cwd
        var isDirectory: ObjCBool = false
        while !(fileManager.fileExists(atPath: dir, isDirectory: &isDirectory) && isDirectory.boolValue) {
            let parent = (dir as NSString).deletingLastPathComponent
            if parent == dir || parent.isEmpty { break }
            dir = parent
        }
        let missing = dir != cwd
        // The .git search below walks further up and reassigns `dir`, so
        // the walk's stopping point is kept for the note's level.
        let nearestExisting = dir
        while true {
            let git = (dir as NSString).appendingPathComponent(".git")
            var gitIsDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: git, isDirectory: &gitIsDirectory) {
                return gitIsDirectory.boolValue ? Project(rootPath: dir, kind: .repository) : project(forGitFile: git, in: dir, cwd: cwd)
            }
            let parent = (dir as NSString).deletingLastPathComponent
            if parent == dir || parent.isEmpty {
                if missing {
                    let undeterminable = !fileManager.isExecutableFile(atPath: nearestExisting)
                    // A working directory from another machine: missing
                    // here, no repository around it, outside the home
                    // folder, and the walk could see that it is absent. It
                    // writes no note; the foreign project matcher summarizes
                    // these directories (spec 051 FR-004, FR-006).
                    if !undeterminable && !isInsideHome(cwd) {
                        return Project(rootPath: cwd, kind: .foreign)
                    }
                    // `fileExists` is false for an absent directory and for
                    // one that a search-permission failure hides alike: when
                    // the nearest existing ancestor denies search, the walk
                    // could determine nothing below it, so the note stays a
                    // warning and names the blocking ancestor instead of the
                    // routine info of a deleted directory (design 2026-12-18).
                    // A failure hidden inside a symlink resolution or a macOS
                    // privacy denial (TCC) stays invisible: the APIs cannot
                    // tell it from absence, so such a case keeps the routine
                    // info (design 2026-12-18).
                    notes.append(ProjectFallbackNote(
                        text: undeterminable
                            ? "project fallback for \(cwd): directory not found or no search permission on \(nearestExisting)"
                            : "project fallback for \(cwd): directory not found",
                        level: undeterminable ? .warning : .info))
                }
                return Project(rootPath: cwd)
            }
            dir = parent
        }
    }

    /// True when `cwd` is the home folder or lies below it, compared by
    /// whole folder names, so `/Users/ux` is not inside `/Users/u` (spec
    /// 051 FR-004).
    private func isInsideHome(_ cwd: String) -> Bool {
        let path = Self.comparable(cwd)
        if home == "/" { return true }
        return path == home || path.hasPrefix(home + "/")
    }

    /// `standardizingPath` drops a leading `/private` only for paths that
    /// exist, so a missing folder below `/private/var` and its existing
    /// home `/var/...` would compare apart; both are reduced to the short
    /// spelling first.
    private static func comparable(_ path: String) -> String {
        for prefix in ["/private/var/", "/private/tmp/", "/private/etc/"] where path.hasPrefix(prefix) {
            return String(path.dropFirst("/private".count))
        }
        return path
    }

    /// A `.git` file points at the real git directory. A worktree's points at
    /// `<common>/worktrees/<name>`, whose `commondir` leads back to the main
    /// repository; anything else (a submodule) is its own project.
    private func project(forGitFile git: String, in dir: String, cwd: String) -> Project {
        guard let text = try? String(contentsOfFile: git, encoding: .utf8),
              let line = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("gitdir:") }) else {
            notes.append(ProjectFallbackNote(text: "project fallback for \(cwd): unreadable .git file at \(git)", level: .warning))
            return Project(rootPath: cwd)
        }
        var gitdir = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        guard !gitdir.isEmpty else {
            notes.append(ProjectFallbackNote(text: "project fallback for \(cwd): empty gitdir in \(git)", level: .warning))
            return Project(rootPath: cwd)
        }
        if !gitdir.hasPrefix("/") { gitdir = (dir as NSString).appendingPathComponent(gitdir) }
        gitdir = (gitdir as NSString).standardizingPath

        // A readable `.git` file makes every result below a repository
        // (spec 051 FR-005).
        let container = ((gitdir as NSString).deletingLastPathComponent as NSString).lastPathComponent
        guard container == "worktrees",
              let raw = try? String(contentsOfFile: (gitdir as NSString).appendingPathComponent("commondir"), encoding: .utf8) else {
            return Project(rootPath: dir, kind: .repository)
        }
        var common = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !common.isEmpty else { return Project(rootPath: dir, kind: .repository) }
        if !common.hasPrefix("/") { common = (gitdir as NSString).appendingPathComponent(common) }
        common = (common as NSString).standardizingPath
        // `<repo>/.git` and `<repo>/.bare` sit inside the repository; a bare
        // clone such as `project.git` is the repository itself.
        let hidden = (common as NSString).lastPathComponent.hasPrefix(".")
        return Project(rootPath: hidden ? (common as NSString).deletingLastPathComponent : common, kind: .repository)
    }
}
