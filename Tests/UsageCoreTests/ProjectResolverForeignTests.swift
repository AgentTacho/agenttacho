import Foundation
import Testing
@testable import UsageCore

/// Project kinds and foreign working directories (spec 051 FR-004 to FR-006,
/// data-model.md `Project.kind`, contracts/project-matching.md
/// "ProjectResolver").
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
}
