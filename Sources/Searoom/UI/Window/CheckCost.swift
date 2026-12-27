import SwiftUI

/// What the chosen schedule costs, from checks that already ran on this Mac.
struct CheckCost: View {
    let checks: [Check]
    let every: Int
    let parts: Set<Part>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let usual = ScheduleCost.usual(checks, parts) {
                let cost = ScheduleCost(usual, every: every)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: cost.isHeavy ? "exclamationmark.triangle.fill" : "gauge.medium")
                        .accessibilityHidden(true)
                    Text(Self.summary(cost, usual)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundColor(cost.isHeavy ? Theme.care : Theme.ink)
                if !usual.background && cost.perDay > 0 {
                    Text("Counted from checks you started. Automatic ones run slower.").foregroundColor(Theme.soft)
                }
            } else {
                Text("After the next \(Part.name(parts).lowercased()) you will see here how long it takes on this Mac.")
                    .foregroundColor(Theme.soft)
            }
            if !checks.isEmpty { log }
        }
        .font(.system(size: 11))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 7))
        .padding(.bottom, 12)
    }

    private var log: some View {
        Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 3) {
            GridRow {
                Text("Last checks on this Mac").gridColumnAlignment(.leading)
                Text("Took")
                Text("Processor")
                Text("What")
            }
            .foregroundColor(Theme.soft)
            ForEach(checks.suffix(Check.kept).reversed(), id: \.at) { check in
                GridRow {
                    Text(Format.moment(check.at) + (check.background ? "" : ", started by you"))
                    Text(Format.duration(check.took))
                    Text(Format.duration(check.cpu))
                    Text(Part.name(check.checked).replacingOccurrences(of: " check", with: ""))
                }
            }
        }
        .monospacedDigit()
    }

    static func summary(_ cost: ScheduleCost, _ usual: Check) -> String {
        let took = Format.duration(usual.took)
        let cpu = Format.duration(usual.cpu)
        if cost.perDay == 0 { return "Runs only when you press Check now. A check takes about \(took)." }
        if cost.perDay <= 1 {
            return "One check a \(cost.perDay < 1 ? "week" : "day"): about \(took), \(cpu) of processor time."
        }
        let (running, processor) = (Format.duration(cost.running), Format.duration(cost.cpu))
        let total = "\(Int(cost.perDay)) checks a day: about \(running) in total, \(processor) of processor time."
        return cost.isHeavy ? total + " Sizes change slowly, so once or twice a day is usually enough." : total
    }
}
