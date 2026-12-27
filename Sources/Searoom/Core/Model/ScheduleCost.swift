/// What a schedule costs a day: the usual check multiplied by how often it runs.
struct ScheduleCost {
    let perDay: Double
    /// Seconds a day.
    let running: Double
    let cpu: Double

    init(_ check: Check, every hours: Int) {
        perDay = hours == Schedule.never ? 0 : Double(Schedule.day) / Double(hours)
        running = check.took * perDay
        cpu = check.cpu * perDay
    }

    /// More than half an hour of disk reading a day is a lot for sizes that change slowly.
    var isHeavy: Bool { running > 0.5 * .hour }

    /// The median, because one check next to a busy build says little.
    /// Automatic checks run slower, so they count first.
    static func usual(_ all: [Check], _ parts: Set<Part> = Part.everything) -> Check? {
        let checks = all.filter { $0.checked == parts }
        let automatic = checks.filter(\.background)
        let sample = automatic.isEmpty ? checks : automatic
        guard var usual = sample.last else { return nil }
        usual.took = sample.map(\.took).sorted()[sample.count / 2]
        usual.cpu = sample.map(\.cpu).sorted()[sample.count / 2]
        return usual
    }
}
