import Foundation
import Testing
@testable import UsageCore

/// The invented remote paths of the spec 051 tests (`/sandbox/...`,
/// `/home/dev/...`, FR-013) are foreign only while they are absent on the
/// test machine; a host that has them (an OpenShell sandbox runs in
/// `/sandbox`) fails this precondition instead of a misleading assertion.
func requireInventedRemotePathsAbsent() throws {
    for path in ["/sandbox", "/home/dev"] {
        try #require(!FileManager.default.fileExists(atPath: path),
                     "\(path) exists on this machine, so the spec 051 remote paths are not foreign here")
    }
}

/// Project kinds and foreign working directories (spec 051 FR-004 to FR-006).
@Suite struct ProjectResolverForeignTests {
    private func clean(_ url: URL) -> String { (url.path as NSString).standardizingPath }

    private func makeRepo(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.appendingPathComponent(".git"), withIntermediateDirectories: true)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    // MARK: Project.Kind (T002)

    @Test func workingDirectoriesInsideARepositoryResolveToKindRepository() throws {
        let root = try makeTempDirectory("kind-repo")
        defer { try? FileManager.default.removeItem(at: root) }
        // A plain git folder.
        let repo = root.appendingPathComponent("agenttacho")
        try makeRepo(repo)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent("src"), withIntermediateDirectories: true)
        // A worktree whose `.git` file points back at the main repository.
        let worktree = root.appendingPathComponent("agenttacho-feature")
        let gitdir = repo.appendingPathComponent(".git/worktrees/agenttacho-feature")
        try write("../..\n", to: gitdir.appendingPathComponent("commondir"))
        try write("gitdir: \(gitdir.path)\n", to: worktree.appendingPathComponent(".git"))
        // A worktree of a bare clone named `project.git`.
        let bare = root.appendingPathComponent("src/project.git")
        let bareGitdir = bare.appendingPathComponent("worktrees/feature")
        try write("../..\n", to: bareGitdir.appendingPathComponent("commondir"))
        let bareWorktree = root.appendingPathComponent("src/feature")
        try write("gitdir: \(bareGitdir.path)\n", to: bareWorktree.appendingPathComponent(".git"))

        let resolver = ProjectResolver()
        #expect(resolver.project(forCwd: repo.path)?.kind == .repository)
        #expect(resolver.project(forCwd: repo.appendingPathComponent("src").path)?.kind == .repository)
        let fromWorktree = resolver.project(forCwd: worktree.path)
        #expect(fromWorktree?.rootPath == clean(repo))
        #expect(fromWorktree?.kind == .repository)
        let fromBare = resolver.project(forCwd: bareWorktree.path)
        #expect(fromBare?.rootPath == clean(bare))
        #expect(fromBare?.name == "project.git")
        #expect(fromBare?.kind == .repository)
    }

    @Test func existingFolderWithoutRepositoryResolvesToKindFolder() throws {
        let root = try makeTempDirectory("kind-folder")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let resolver = ProjectResolver()
        let project = resolver.project(forCwd: folder.path)
        #expect(project?.rootPath == clean(folder))
        #expect(project?.kind == .folder)
    }

    @Test func plainInitDefaultsToKindFolder() {
        #expect(Project(rootPath: "/tmp/x").kind == .folder)
    }

    @Test func kindIsNotPartOfIdentity() {
        let repository = Project(rootPath: "/Users/u/code/agenttacho", kind: .repository)
        let folder = Project(rootPath: "/Users/u/code/agenttacho", kind: .folder)
        let foreign = Project(rootPath: "/Users/u/code/agenttacho", kind: .foreign)
        #expect(repository == folder)
        #expect(folder == foreign)
        #expect(repository.hashValue == folder.hashValue)
        #expect(Set([repository, folder, foreign]).count == 1)
    }

    // MARK: Foreign working directories (T004)

    /// A missing path outside the injected home, with no repository and a
    /// searchable ancestor, is foreign and writes no note (spec 051 FR-004,
    /// FR-006).
    @Test func sandboxPathOutsideHomeIsForeignWithoutANote() throws {
        try requireInventedRemotePathsAbsent()
        let home = try makeTempDirectory("foreign-home")
        defer { try? FileManager.default.removeItem(at: home) }

        let resolver = ProjectResolver(home: home.path)
        let project = resolver.project(forCwd: "/sandbox/agenttacho/src")
        #expect(project?.rootPath == "/sandbox/agenttacho/src")
        #expect(project?.name == "src")
        #expect(project?.kind == .foreign)
        #expect(resolver.drainNotes().isEmpty)
    }

    /// Inside the home folder a missing directory is a deleted local folder,
    /// as today (spec 051 FR-004, clarification Q4).
    @Test func missingFolderInsideHomeKeepsTheFolderKindAndNote() throws {
        let home = try makeTempDirectory("foreign-inside-home")
        defer { try? FileManager.default.removeItem(at: home) }
        let gone = home.appendingPathComponent("deleted/project").path

        let resolver = ProjectResolver(home: home.path)
        let project = resolver.project(forCwd: gone)
        #expect(project?.rootPath == (gone as NSString).standardizingPath)
        #expect(project?.kind == .folder)
        let notes = resolver.drainNotes()
        #expect(notes.count == 1)
        #expect(notes.first?.text.hasPrefix("project fallback for \((gone as NSString).standardizingPath): directory not found") == true)
        #expect(notes.first?.level == .info)
    }

    /// `<home>x` shares a string prefix with `<home>` but is outside it:
    /// the comparison is by whole folder names (spec 051 FR-004).
    @Test func homePrefixWithoutSeparatorIsOutsideHome() throws {
        let root = try makeTempDirectory("foreign-prefix")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("u")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let gone = root.appendingPathComponent("ux/code/agenttacho").path

        let resolver = ProjectResolver(home: home.path)
        #expect(resolver.project(forCwd: gone)?.kind == .foreign)
        #expect(resolver.drainNotes().isEmpty)
        // The home folder itself and a missing folder right below it are inside.
        #expect(resolver.project(forCwd: home.appendingPathComponent("gone").path)?.kind == .folder)
    }

    /// `/private/var/...` and `/var/...` name the same folder: a missing
    /// folder below the home stays inside it whichever spelling the home and
    /// the working directory use (spec 051 FR-004).
    @Test func privatePrefixSpellingsCompareAsTheSameHome() throws {
        let root = try makeTempDirectory("foreign-private")
        defer { try? FileManager.default.removeItem(at: root) }
        let short = (root.path as NSString).standardizingPath
        try #require(short.hasPrefix("/var/") || short.hasPrefix("/tmp/"), "the temporary folder is expected below /var or /tmp")
        let home = short + "/h"
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)

        let resolver = ProjectResolver(home: home)
        #expect(resolver.project(forCwd: "/private" + home + "/gone/project")?.kind == .folder)
        #expect(resolver.drainNotes().count == 1)

        let privateHome = ProjectResolver(home: "/private" + home)
        #expect(privateHome.project(forCwd: home + "/gone/other")?.kind == .folder)
        #expect(privateHome.drainNotes().count == 1)
    }

    /// A deleted worktree inside home still belongs to its repository and is
    /// never foreign (spec 051 edge cases).
    @Test func deletedWorktreeInsideHomeStillResolvesToItsRepository() throws {
        let home = try makeTempDirectory("foreign-worktree")
        defer { try? FileManager.default.removeItem(at: home) }
        let repo = home.appendingPathComponent("code/agenttacho")
        try makeRepo(repo)
        let worktree = repo.appendingPathComponent(".claude/worktrees/051-remote-sandbox-usage")

        let resolver = ProjectResolver(home: home.path)
        let project = resolver.project(forCwd: worktree.path)
        #expect(project?.rootPath == clean(repo))
        #expect(project?.kind == .repository)
        #expect(resolver.drainNotes().isEmpty)
    }

    /// Foreign results are cached like any other: repeated lookups do not
    /// walk the file system again (spec 051 SC-004).
    @Test func repeatedForeignLookupsHitTheCache() throws {
        try requireInventedRemotePathsAbsent()
        let home = try makeTempDirectory("foreign-cache")
        defer { try? FileManager.default.removeItem(at: home) }

        let resolver = ProjectResolver(home: home.path)
        for _ in 0..<5 {
            #expect(resolver.project(forCwd: "/sandbox/agenttacho")?.kind == .foreign)
            #expect(resolver.project(forCwd: "/home/dev/agenttacho/src")?.kind == .foreign)
        }
        #expect(resolver.lookups == 2)
    }

    /// When the nearest existing ancestor denies search, the walk could
    /// determine nothing below it: the directory is not foreign and keeps
    /// today's warning (spec 051 FR-004: absence must be determinable).
    @Test func unsearchableAncestorOutsideHomeKeepsTheWarningAndFolderKind() throws {
        let root = try makeTempDirectory("foreign-unsearchable")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let secret = root.appendingPathComponent("secret")
        try FileManager.default.createDirectory(at: secret, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: secret.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: secret.path) }
        let gone = secret.appendingPathComponent("project").path

        let resolver = ProjectResolver(home: home.path)
        let project = resolver.project(forCwd: gone)
        #expect(project?.kind == .folder)
        let notes = resolver.drainNotes()
        #expect(notes.count == 1)
        #expect(notes.first?.level == .warning)
        #expect(notes.first?.text.contains("no search permission on") == true)
    }
}
