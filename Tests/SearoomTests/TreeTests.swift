import Foundation
import Testing

@testable import Searoom

@Suite struct TreeTests {
    let box: Sandbox
    var home: String { box.home }

    init() throws { box = try Sandbox() }

    /// Threads finish in a different order every time, and nobody may notice.
    @Test func resultDoesNotDependOnThreads() throws {
        for project in 0..<20 {
            for folder in ["src/deep/er", "node_modules/a/node_modules/b", ".git/objects", "docs"] {
                try box.write("\(home)/p\(project)/\(folder)/file", String(repeating: "x", count: 5000 * (project + 1)))
            }
            link("\(home)/p\(project)/docs/file", "\(home)/p\((project + 7) % 20)/src/linked\(project)")
        }
        let single = Tree.measure([home], threads: 1)
        #expect(single.repos.count == 20 && single.dependencies.count == 20 && single.folders.count == 1 + 20 * 11)
        for _ in 0..<20 {
            let tree = Tree.measure([home], threads: 8)
            #expect(tree.repos == single.repos && tree.dependencies == single.dependencies)
            #expect(tree.folders.mapValues(\.size) == single.folders.mapValues(\.size))
            #expect(tree.folders.mapValues(\.newest) == single.folders.mapValues(\.newest))
        }
    }

    @Test func hardLinksCountOnceAndSkippedFoldersDoNot() throws {
        try box.fill(home + "/a/one", 5)
        link(home + "/a/one", home + "/b")
        try box.fill(home + "/skip/x", 5)
        let tree = Tree.measure([home], skip: [home + "/skip"])
        #expect((5_000_000..<6_000_000).contains(tree.size(home)) && !tree.has(home + "/skip"))
        // The same file in a second root has been counted already.
        try box.write(home + "/c/other")
        link(home + "/a/one", home + "/c/two")
        #expect(Tree.measure([home + "/a", home + "/c"]).size(home + "/c") < 1_000_000)
    }

    /// A changed file is a sign of work in every folder it is linked from.
    @Test func linkedFileIsASignOfWork() throws {
        try box.write(home + "/a/file")
        try FileManager.default.createDirectory(atPath: home + "/b", withIntermediateDirectories: true)
        link(home + "/a/file", home + "/b/file")
        let tree = Tree.measure([home])
        #expect(tree.newest(home + "/a") > 0 && tree.newest(home + "/a") == tree.newest(home + "/b"))
    }

    @Test func dependenciesAreNoSignOfWork() throws {
        try box.write(home + "/app/main.js")
        box.age(home)
        try box.write(home + "/app/node_modules/x/new.js")
        #expect(Tree.measure([home]).newest(home + "/app") < old + 1)
    }
}
