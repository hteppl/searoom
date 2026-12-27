import Foundation

/// What Docker can give back. Volumes are never called safe: they are where databases live.
enum Docker {
    private static let builtIdleDays = 14.0
    private static let smallest = 1_000_000
    private static let pruneCache = ["builder", "prune", "--all", "--force"]
    private static let units = ["B": 1.0, "kB": 1e3, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]

    static func parseSize(_ text: String) -> Int {
        guard let match = text.prefixMatch(of: #/\s*([\d.]+)\s*([kKMGT]?B)/#),
            let number = Double(match.1), let unit = units[String(match.2)]
        else { return 0 }
        return Int(number * unit)
    }

    /// One row of Docker's answer. A missing field reads as empty, and no rule treats empty as unused.
    struct Row {
        let values: [String: Any]
        subscript(_ key: String) -> String { values[key].map { $0 as? String ?? "\($0)" } ?? "" }
        /// An unreadable date counts as today, so nothing looks older than it is.
        var created: Double { parseToolDate(self["CreatedAt"]) ?? Date().timeIntervalSince1970 }
        var reference: String { "\(self["Repository"]):\(self["Tag"])" }
    }

    static func scan() -> [Finding]? {
        guard Tool.find("docker") != nil else { return nil }
        guard isLocal() else {
            return [Finding(.docker, .keep, title: t("docker.remote"), why: t("docker.remote.why"), size: 0)]
        }
        let answer = Tool.run(["docker", "system", "df", "-v", "--format", "json"], timeout: 180)
        guard let answer, answer.status == 0,
            let data = try? JSONSerialization.jsonObject(with: answer.bytes) as? [String: Any], !data.isEmpty
        else {
            return [Finding(.docker, .keep, title: t("docker.off"), why: t("docker.off.why"), size: 0)]
        }
        return build(data, origins: imageOrigins)
    }

    /// The docker command may be set to work with a server.
    /// Nothing there may be touched, and it is not this disk anyway.
    static func isLocal() -> Bool {
        if let host = ProcessInfo.processInfo.environment["DOCKER_HOST"], !host.isEmpty {
            return host.hasPrefix("unix://")
        }
        let answer = Tool.run(["docker", "context", "inspect", "--format", "{{.Endpoints.docker.Host}}"])
        guard let answer, answer.status == 0 else { return false }
        return answer.text.trimmed.hasPrefix("unix://")
    }

    /// The only commands the app may run: none of them can force a removal or reach something in use.
    static func isAllowed(_ command: [String]) -> Bool {
        if command == pruneCache { return true }
        return command.count == 3 && ["image", "container", "volume"].contains(command[0]) && command[1] == "rm"
            && !command[2].isEmpty && !command[2].hasPrefix("-")
    }

    /// "Pull" or "Build" per image id. Empty on Docker versions that do not record it.
    private static func imageOrigins(_ ids: [String]) -> [String: Set<String>] {
        guard !ids.isEmpty, let result = Tool.run(["docker", "image", "inspect"] + ids),
            let rows = try? JSONSerialization.jsonObject(with: result.bytes) as? [[String: Any]]
        else { return [:] }
        return Dictionary(
            rows.compactMap { row in
                (row["Id"] as? String).map { ($0, Set((row["Identity"] as? [String: Any] ?? [:]).keys)) }
            },
            uniquingKeysWith: { $1 }
        )
    }

    /// Turns the answer of `docker system df -v` into findings.
    /// `origins` gets image ids and returns how each image came here, see `imageOrigins`.
    static func build(_ data: [String: Any], origins: ([String]) -> [String: Set<String>]) -> [Finding] {
        func rows(_ key: String) -> [Row] { (data[key] as? [[String: Any]] ?? []).map(Row.init) }
        let found =
            [buildCache(rows("BuildCache"))] + images(rows("Images"), origins: origins)
            + [stoppedContainers(rows("Containers"))] + volumes(rows("Volumes"))
        return found.compactMap(\.self)
    }

    /// nil when there is too little to be worth a line. `key` is the text key of the title.
    private static func finding(
        _ verdict: Verdict,
        _ key: String,
        _ items: [Item],
        what: String,
        why: String? = nil,
        commands: [[String]] = [],
        ids: [String: String] = [:],
        facts: [Fact] = [],
        preselect: Bool = false
    ) -> Finding? {
        let size = items.reduce(0) { $0 + $1.size }
        if size < smallest { return nil }
        return Finding(
            .docker,
            verdict,
            title: t(key),
            why: why ?? t("\(key).why"),
            size: size,
            action: commands.isEmpty ? nil : Action(kind: .docker, what: what, commands: commands, ids: ids),
            facts: [Fact(nil, t("docker.items", ["n": items.count]))] + facts,
            preselect: preselect,
            items: items.sorted { $0.size > $1.size }
        )
    }

    private static func buildCache(_ rows: [Row]) -> Finding? {
        let unused = rows.filter { $0["InUse"] == "false" && $0["Shared"] == "false" }
        let items = unused.map { row in
            Item(
                name: row["Description"],
                size: parseSize(row["Size"]),
                changed: parseToolDate(row["LastUsedAt"]) ?? 0
            )
        }
        return finding(
            .safe,
            "docker.cache",
            items,
            what: "build-cache",
            why: t("back.rebuild"),
            commands: [pruneCache],
            facts: [Fact(nil, t("docker.cache.all")), Fact(nil, t("docker.shrink"))],
            preselect: true
        )
    }

    private static func images(_ rows: [Row], origins: ([String]) -> [String: Set<String>]) -> [Finding?] {
        let unused = rows.filter { $0["Containers"] == "0" }
        let dangling = unused.filter { $0["Tag"] == "<none>" && $0["Repository"] == "<none>" }
        let untagged = finding(
            .safe,
            "docker.dangling",
            dangling.map { row in
                let id = row["ID"].hasPrefix("sha256:") ? row["ID"].dropping(7) : row["ID"]
                return Item(name: String(id.prefix(12)), size: parseSize(row["UniqueSize"]), changed: row.created)
            },
            what: "dangling-images",
            commands: dangling.map { ["image", "rm", $0["ID"]] },
            preselect: true
        )

        let tagged = unused.filter { $0["Tag"] != "<none>" && !$0["Tag"].isEmpty }
        let known = origins(Set(tagged.map { $0["ID"] }).sorted())
        // An image of unknown origin counts as built here: it may exist nowhere else.
        func isPulled(_ row: Row) -> Bool {
            guard let origin = known[row["ID"]] else { return false }
            return !origin.isEmpty && !origin.contains("Build")
        }
        func named(_ verdict: Verdict, _ key: String, _ images: [Row]) -> Finding? {
            finding(
                verdict,
                key,
                images.map { Item(name: $0.reference, size: parseSize($0["UniqueSize"]), changed: $0.created) },
                what: key,
                // One command per image: a single image that is suddenly in use must not stop the rest.
                commands: images.map { ["image", "rm", $0.reference] },
                ids: Dictionary(images.map { ($0.reference, $0["ID"]) }, uniquingKeysWith: { $1 })
            )
        }
        let edge = Date().timeIntervalSince1970 - builtIdleDays * .day
        return [
            untagged,
            named(.safe, "docker.pulled", tagged.filter(isPulled)),
            named(.review, "docker.built", tagged.filter { !isPulled($0) && $0.created < edge }),
        ]
    }

    private static func stoppedContainers(_ rows: [Row]) -> Finding? {
        let stopped = rows.filter { ["exited", "created", "dead"].contains($0["State"]) }
        let items = stopped.map { row in
            Item(
                name: row["Names"],
                size: parseSize(row["Size"]),
                changed: row.created,
                note: "\(row["Image"]), \(row["Status"])"
            )
        }
        return finding(
            .review,
            "docker.stopped",
            items,
            what: "stopped",
            commands: stopped.map { ["container", "rm", $0["ID"]] }
        )
    }

    private static func volumes(_ rows: [Row]) -> [Finding?] {
        func isAnonymous(_ row: Row) -> Bool { row["Labels"].contains("com.docker.volume.anonymous") }
        let unused = rows.filter { $0["Links"] == "0" }
        let anonymous = unused.filter(isAnonymous)
        let named = unused.filter { !isAnonymous($0) }.map { row in
            let project = row["Labels"].firstMatch(of: #/com\.docker\.compose\.project=([^,]+)/#)
            return Item(
                name: row["Name"],
                size: parseSize(row["Size"]),
                note: project.map { t("docker.project", ["name": $0.1]) } ?? ""
            )
        }
        return [
            finding(
                .review,
                "docker.anon",
                anonymous.map { Item(name: $0["Name"], size: parseSize($0["Size"])) },
                what: "anonymous-volumes",
                commands: anonymous.map { ["volume", "rm", $0["Name"]] }
            ),
            finding(.keep, "docker.named", named, what: "named-volumes"),
        ]
    }

    /// Size of the virtual disk, readable even when macOS hides the rest of the container folder.
    static func diskImageSize(home: String) -> Int {
        var info = stat()
        return stat("\(home)/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw", &info) == 0
            ? info.allocated : 0
    }

    static func diskPaths(home: String) -> [String] {
        [
            "Library/Containers/com.docker.docker", ".orbstack", ".colima",
            "Library/Group Containers/HUAQ24HBR6.dev.orbstack",
        ].map { "\(home)/\($0)" }
    }
}
