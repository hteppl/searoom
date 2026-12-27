import Foundation
import Testing

@testable import Searoom

@Suite struct LayoutTests {
    static let small = CGRect(x: 0, y: 70, width: 1440, height: 805)

    @Test(arguments: [
        small, CGRect(x: 0, y: 60, width: 1280, height: 715), CGRect(x: 0, y: 50, width: 1024, height: 590),
        CGRect(x: 0, y: 70, width: 1728, height: 1010), CGRect(x: 0, y: 80, width: 2560, height: 1335),
        CGRect(x: 0, y: 80, width: 3440, height: 1335), CGRect(x: 1440, y: -400, width: 1080, height: 1870),
    ])
    func firstFrameIsComfortable(visible: CGRect) {
        let frame = Layout.firstFrame(visible)
        #expect(visible.contains(frame))
        #expect((720...900).contains(frame.width) && (540...820).contains(frame.height))
        #expect(frame.width * frame.height <= 0.72 * visible.width * visible.height)
    }

    @Test func windowFromADisconnectedMonitorComesBack() {
        #expect(Layout.fit(CGRect(x: 3000, y: 900, width: 1600, height: 1200), Self.small) == Self.small)
        #expect(
            Layout.fit(CGRect(x: -500, y: 100, width: 800, height: 600), Self.small)
                == CGRect(x: 0, y: 100, width: 800, height: 600)
        )
    }

    @Test func windowRememberedTooSmallGrowsBack() {
        #expect(
            Layout.fit(CGRect(x: 1400, y: 100, width: 90, height: 60), Self.small)
                == CGRect(x: 840, y: 100, width: 600, height: 540)
        )
    }

    @Test func windowThatFitsIsNotMoved() {
        let frame = CGRect(x: 200, y: 150, width: 800, height: 600)
        #expect(Layout.fit(frame, Self.small) == frame)
    }

    @Test func menuBarItemMustFitBesideTheNotch() {
        #expect(!Layout.fitsBesideNotch(width: 94, right: 917, freeFrom: 825))
        #expect(Layout.fitsBesideNotch(width: 92, right: 917, freeFrom: 825))
        #expect(Layout.fitsBesideNotch(width: 94, right: 50, freeFrom: nil))
    }

    @Test func menuBarShowsWholeGigabytes() {
        #expect(Format.short(35_600_000_000) == "36 GB")
        #expect(Format.short(9_400_000_000) == Format.size(9_400_000_000))
        #expect(Format.short(1_200_000_000_000) == Format.size(1_200_000_000_000))
    }
}

@Suite struct SettingsTests {
    @Test func damagedFieldKeepsTheRest() throws {
        let config = try JSONDecoder().decode(
            Config.self,
            from: Data(#"{"scan_hour": 99, "scan_every_hours": 1, "repo_idle_days": "x", "hidden": ["a"]}"#.utf8)
        )
        #expect(config.scanHour == 23 && config.scanEvery == 24 && config.repoIdleDays == 60 && config.hidden == ["a"])
    }

    @Test func partsInSettings() throws {
        func parts(_ list: String) throws -> Set<Part> {
            try JSONDecoder().decode(Config.self, from: Data(#"{"skip_parts": \#(list)}"#.utf8)).parts
        }
        #expect(try parts(#"["repos", "from a later version"]"#) == Part.everything.subtracting([.repos]))
        #expect(try parts(#"["docker", "caches", "repos", "deps", "agents", "files", "apps"]"#) == Part.everything)
        #expect(try parts("5") == Part.everything)
    }

    @Test func excludedFoldersInSettings() throws {
        let config = try JSONDecoder().decode(
            Config.self,
            from: Data(#"{"excluded_folders": ["/h/Work", "/", "", "h", "/h/../x"]}"#.utf8)
        )
        #expect(config.excluded == ["/h/Work"])
        #expect(
            ["/h/Work", "/h/work/a", "/h", "/H/WORK"].allSatisfy(config.protects) && !config.protects("/h/Workshop")
                && !config.protects("/h/other")
        )
    }

    @Test func resultSurvivesSaving() throws {
        let box = try Sandbox()
        let finding = Finding(
            .docker,
            .safe,
            title: "a",
            why: "b",
            size: 5,
            action: Action(kind: .docker, commands: [["x"]]),
            facts: [Fact(nil, "n"), Fact(false, "no")]
        )
        let result = ScanResult(
            at: 1,
            took: 2,
            total: 3,
            free: 4,
            fullAccess: false,
            folders: 5,
            segments: [.init(group: .appData, size: 6)],
            findings: [finding],
            sums: [:]
        )
        #expect(Storage(box.host).save(result))
        let saved = try #require(Storage(box.host).scan())
        #expect(saved.findings == [finding] && saved.segments == result.segments)
    }

    /// Deleted items leave the summary at once, and with free space it always adds up to the whole disk.
    @Test func summaryAfterDeletion() {
        let docker = Finding(
            .docker,
            .safe,
            title: "Images",
            why: "",
            size: 200_000_000,
            action: Action(kind: .docker, commands: [["x"]])
        )
        let cache = Finding(
            .caches,
            .safe,
            title: "pip",
            why: "",
            size: 100_000_000,
            path: "/h/Library/Caches/pip"
        )
        var result = ScanResult(
            at: 1,
            took: 1,
            total: 2_000_000_000,
            free: 1_000_000_000,
            fullAccess: false,
            folders: 1,
            segments: [
                .init(group: .docker, size: 500_000_000), .init(group: .caches, size: 300_000_000),
                .init(group: .system, size: 150_000_000),
            ],
            findings: [docker, cache],
            sums: [:]
        )
        result.remove(docker.id, home: "/h")
        result.remove(cache.id, home: "/h")
        let usage = result.usage(of: System.Space(total: 2_000_000_000, free: 1_300_000_000))
        #expect(result.findings.isEmpty)
        #expect(
            usage.map(\.group) == [.docker, .caches, .system, .rest]
                && usage.map(\.size) == [300_000_000, 200_000_000, 150_000_000, 50_000_000]
        )
    }

    @Test(arguments: [
        ("/h/Library/Caches/x", DiskGroup.caches), ("/h/.npm/_cacache", DiskGroup.caches),
        ("/h/Library/Developer", DiskGroup.appData), ("/h/.gradle", DiskGroup.tools),
        ("/Applications/X.app", DiskGroup.apps), ("/h/code/app", DiskGroup.projects),
        ("/h/Downloads/a.dmg", DiskGroup.personal), ("/opt/homebrew/x", DiskGroup.tools),
    ])
    func summaryGroup(path: String, group: DiskGroup) { #expect(DiskGroup.containing(path, home: "/h") == group) }

    /// Once a day at the chosen hour; if the Mac slept through it, right after waking up.
    @Test func schedule() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func at(_ day: Int, _ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour))!
        }
        func due(_ now: Date, _ last: Date?, every: Int = Schedule.day) -> Bool {
            Schedule.isDue(now: now, last: last?.timeIntervalSince1970, every: every, at: 12, calendar: calendar)
        }
        #expect(due(at(5, 9), nil))
        #expect(!due(at(5, 9), at(4, 13)))
        #expect(due(at(5, 12), at(4, 13)))
        #expect(!due(at(5, 18), at(5, 12)))
        #expect(due(at(9, 18), at(5, 12)))
        #expect(due(at(5, 9), at(3, 13)))

        #expect(
            !due(at(5, 10), at(5, 9), every: 2) && due(at(5, 11), at(5, 9), every: 2)
                && due(at(6, 3), at(5, 9), every: 12)
        )
        #expect(!due(at(11, 23), at(5, 12), every: Schedule.week) && due(at(12, 12), at(5, 12), every: Schedule.week))
        #expect(!due(at(12, 9), at(5, 12), every: Schedule.week) && due(at(20, 1), at(5, 12), every: Schedule.week))
        #expect(!due(at(28, 12), at(5, 12), every: Schedule.never) && !due(at(5, 12), nil, every: Schedule.never))
        #expect(due(at(5, 9), at(9, 12)))
    }

    @Test func onlyTheLatestChecksAreKept() throws {
        let storage = Storage(try Sandbox().host)
        for number in 0..<Check.kept + 5 {
            storage.append(Check(at: Double(number), took: 90, cpu: 30, read: 1, written: 1, background: true))
        }
        #expect(storage.checks().count == Check.kept && storage.checks().last?.at == Double(Check.kept + 4))
    }

    @Test func deletionHistoryDoesNotGrowForever() throws {
        let box = try Sandbox()
        let storage = Storage(box.host)
        let file = storage.historyFile
        for number in 0..<3000 { storage.appendHistory(["row": "\(number) " + String(repeating: "x", count: 200)]) }
        let data = try #require(FileManager.default.contents(atPath: file))
        #expect(data.count <= Storage.historyLimit + 300)
        let rows = String(decoding: data, as: UTF8.self).split(separator: "\n").map {
            try? JSONDecoder().decode([String: String].self, from: Data($0.utf8))
        }
        #expect(rows.count > 300 && rows.allSatisfy { $0 != nil } && rows.last??["row"]?.hasPrefix("2999 ") == true)
        #expect(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int == 0o600)
    }

    @Test func costOfASchedule() throws {
        func check(_ took: Double, _ cpu: Double, background: Bool) -> Check {
            Check(at: 0, took: took, cpu: cpu, read: 1, written: 1, background: background)
        }
        #expect(
            ScheduleCost.usual([]) == nil && ScheduleCost.usual([check(90, 37, background: true)], Part.light) == nil
        )
        #expect(ScheduleCost.usual([check(90, 37, background: false)])?.took == 90)
        let usual = try #require(
            ScheduleCost.usual([
                check(300, 40, background: true), check(900, 60, background: true), check(280, 38, background: true),
                check(90, 37, background: false),
            ])
        )
        #expect(usual.took == 300 && usual.cpu == 40)
        #expect(ScheduleCost(usual, every: 2).isHeavy && ScheduleCost(usual, every: 2).running == 3600)
        #expect(!ScheduleCost(usual, every: 12).isHeavy && !ScheduleCost(usual, every: Schedule.never).isHeavy)
    }

    @Test func durations() {
        #expect([4, 60, 94, 1140, 7500].map(Format.duration) == ["4 s", "1 min", "1 min 34 s", "19 min", "2 h 5 min"])
    }

    @Test func ageOfTheData() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let expected: [(minutes: Double, text: String)] = [
            (0.5, "just now"), (1, "1 minute ago"), (59, "59 minutes ago"), (60, "1 hour ago"), (600, "10 hours ago"),
            (2820, "47 hours ago"), (2880, "2 days ago"),
        ]
        for item in expected { #expect(Format.age(1_800_000_000 - item.minutes * 60, now: now) == item.text) }
    }

    /// Every literal key used in the code has a text.
    @Test func textsExist() throws {
        let sources = #filePath.parentPath.parentPath.parentPath + "/Sources"
        for path in Files.filesBelow(sources) where path.hasSuffix(".swift") {
            for match in Files.head(path, limit: 1_000_000).matches(of: #/\bt\("([a-z_.]+)"/#) {
                #expect(texts[String(match.1)] != nil, "\(match.1)")
            }
        }
        for item in Caches.known { #expect(texts[item.back] != nil) }
        for code in GitCheck.Code.allCases { #expect(texts["bad.\(code.rawValue)"] != nil, "\(code)") }
        for key in ["dangling", "pulled", "built", "stopped", "anon", "named"] {
            #expect(texts["docker.\(key)"] != nil && texts["docker.\(key).why"] != nil, "\(key)")
        }
    }
}
