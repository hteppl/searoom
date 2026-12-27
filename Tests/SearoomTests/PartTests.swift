import Foundation
import Testing

@testable import Searoom

/// Checks with some parts switched off, and folders the person excluded.
@Suite(.serialized) final class PartTests {
    let box: Sandbox
    var home: String { box.home }

    init() throws { box = try Sandbox() }

    /// One thing to find for every part that does not need a tool outside the sandbox.
    private func fillHome() throws {
        box.host.docker = {
            [
                Finding(
                    .docker,
                    .safe,
                    title: "Images",
                    why: "",
                    size: 5,
                    action: Action(kind: .docker, commands: [["x"]])
                )
            ]
        }
        try box.fill(home + "/Library/Caches/pip/a.bin", 30)
        // A second pass over a hard link would count it as empty.
        try box.fill(home + "/.cache/uv/a.bin", 30)
        link(home + "/.cache/uv/a.bin", home + "/.cache/uv/b.bin")
        _ = try box.idleRepo()
        try box.write(home + "/web/package.json", "{}")
        try box.fill(home + "/web/node_modules/x.bin", 30)
        try box.fill(home + "/.claude/projects/x/old.jsonl", 25)
        try box.fill(home + "/old-stuff/a.bin", 60)
        for name in ["web", ".claude", "old-stuff"] { box.age("\(home)/\(name)") }
    }

    @Test func everyPartCanBeSwitchedOff() throws {
        try fillHome()
        let sections: [Part: String] = [
            .docker: "docker", .caches: "caches", .repos: "projects", .deps: "deps", .agents: "agents", .files: "files",
        ]
        func ids(_ result: ScanResult, _ keep: (String) -> Bool = { _ in true }) -> [String] {
            result.findings.filter { keep($0.section.rawValue) }.map { "\($0.id) \($0.size) \($0.verdict)" }.sorted()
        }
        let all = box.scan()
        #expect(Set(all.findings.map { $0.section.rawValue }) == Set(sections.values) && all.checked == Part.everything)
        for (part, section) in sections {
            let without = box.scan(Part.everything.subtracting([part]))
            let alone = box.scan([part])
            #expect(ids(without) == ids(all) { $0 != section }, "without \(part)")
            let pair = box.scan([part, .caches])
            for group in without.segments + alone.segments + pair.segments {
                #expect(
                    abs(group.size - (all.segments.first { $0.group == group.group }?.size ?? 0)) < 100_000,
                    "\(group.group), \(part)"
                )
            }
            #expect(ids(pair) == ids(all) { $0 == section || $0 == "caches" }, "\(part) and caches")
            #expect(ids(alone) == ids(all) { $0 == section }, "only \(part)")
        }
    }

    @Test func lightCheckOpensNoProject() throws {
        try fillHome()
        let (result, opened) = box.openedFolders { box.scan(Part.light) }
        #expect(result["pip cache"] != nil && result["Images"] != nil && result.checked == Part.light)
        #expect(
            opened.filter { path in
                ["code", "web", "old-stuff", ".claude"].contains { path.isInside("\(home)/\($0)") }
            } == []
        )
    }

    /// Whatever is chosen, no folder is measured twice, and closed folders stay closed.
    @Test func placesNeverOverlap() throws {
        for path in Caches.places + [
            "Applications", ".Trash", "code", "Library/Containers/com.docker.docker", ".orbstack",
        ] { try box.write("\(home)/\(path)/f") }
        let closed: Set = [home + "/Library/Containers", home + "/.cache/uv"]
        for bits in 1..<(1 << Part.allCases.count) {
            let parts = Set(Part.allCases.enumerated().filter { bits >> $0.offset & 1 == 1 }.map(\.element))
            let (roots, skip) = Part.places(parts, host: box.host, closed: closed)
            #expect(skip.isSuperset(of: closed) && !roots.contains { root in closed.contains { root.isInside($0) } })
            for a in roots {
                for b in roots where a != b && a.isInside(b) {
                    #expect(skip.contains { $0 != b && a.isInside($0) && $0.isInside(b) }, "\(parts): \(a) in \(b)")
                }
            }
        }
    }

    @Test func lightCheckDoesNotFollowLinks() throws {
        try box.fill(box.root + "/elsewhere/_cacache/a.bin", 30)
        symlink(box.root + "/elsewhere", home + "/.npm")
        #expect(box.scan(Part.light).findings.isEmpty)
    }

    @Test func excludedFolderAndEverythingAroundItStay() throws {
        try fillHome()
        for (folder, title) in [
            ("old-stuff", "old-stuff"), ("code/app/sub", "app"), ("code", "app"), ("Library/Caches/pip/x", "pip cache"),
        ] {
            let path = "\(home)/\(folder)"
            #expect(box.scan()[title] != nil)
            let (result, opened) = box.openedFolders { box.scan(excluded: [path]) }
            #expect(result[title] == nil && !opened.contains { $0.isInside(path) }, "\(folder)")
        }
    }

    @Test func folderExcludedAfterTheCheckIsNotDeleted() throws {
        try fillHome()
        let found = try #require(box.scan()["pip cache"])
        var config = Config()
        config.excluded = [home + "/library/caches/PIP/keep"]
        Storage(box.host).save(config)
        let outcome = box.perform(found)
        #expect(!outcome.ok && outcome.message.contains("excluded") && Files.exists(home + "/Library/Caches/pip/a.bin"))
    }
}
