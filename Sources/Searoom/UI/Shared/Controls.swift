import SwiftUI

/// Gray, or blue for the one main action of a window.
struct PlainButton: ButtonStyle {
    var primary = false
    var wide = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(primary ? .medium : .regular)
            .frame(maxWidth: wide ? .infinity : nil)
            .padding(.horizontal, primary ? 16 : 12)
            .padding(.vertical, primary ? 6 : 4)
            .foregroundColor(primary && isEnabled ? .white : Theme.ink)
            .background(primary && isEnabled ? Theme.button : Theme.track, in: RoundedRectangle(cornerRadius: 6))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(isEnabled ? 1 : 0.55)
            .contentShape(Rectangle())
    }
}

/// Text only, for small actions next to something else.
struct LinkButton: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(Theme.link)
            .underline(hovered)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

extension ButtonStyle where Self == PlainButton {
    static var plainGray: PlainButton { PlainButton() }
    static var primary: PlainButton { PlainButton(primary: true) }
}

extension ButtonStyle where Self == LinkButton {
    static var textLink: LinkButton { LinkButton() }
}

/// The system checkbox without a tick is almost invisible on gray, so this one has a border.
struct TickBox: ToggleStyle {
    var alignment = VerticalAlignment.firstTextBaseline
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: alignment, spacing: 9) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(configuration.isOn ? Theme.button : Theme.paper)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(configuration.isOn ? .clear : Theme.soft, lineWidth: 1)
                    )
                    .overlay {
                        if configuration.isOn {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundColor(.white)
                        }
                    }
                    .frame(width: 14, height: 14)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2.5 }
                configuration.label
            }
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A row of exclusive buttons, one of them raised. None is marked when `current` is not among the items.
struct Segments<Value: Hashable, Label: View>: View {
    let items: [Value]
    let current: Value
    var spacing = 4.0
    /// Command and 1, 2, 3… choose the items in order.
    var hasShortcuts = false
    let choose: (Value) -> Void
    @ViewBuilder let label: (Value) -> Label

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                let isCurrent = item == current
                Button {
                    choose(item)
                } label: {
                    label(item)
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, spacing)
                        .background {
                            if isCurrent {
                                RoundedRectangle(cornerRadius: 6).fill(Theme.paper)
                                    .shadow(color: .black.opacity(0.16), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(hasShortcuts ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)"))) : nil)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.track, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// A hairline between rows.
struct Separator: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1) }
}

/// A title and a sentence in the middle of an empty list.
struct EmptyMessage: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Text(text).foregroundColor(Theme.soft).multilineTextAlignment(.center)
        }
        .frame(maxWidth: 380)
        .padding(.top, 56)
        .frame(maxWidth: .infinity)
    }
}

/// A number the person can type. Keeps the last good number when the text is not one.
struct NumberField: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField(unit, text: $text)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 60)
                .focused($isFocused)
                .help("From \(range.lowerBound) to \(range.upperBound)")
                .onSubmit(save)
                .onChange(of: isFocused) { if !$0 { save() } }
            Text(unit).foregroundColor(Theme.soft).frame(width: 30, alignment: .leading)
        }
        .onAppear { text = String(value) }
        .onDisappear(perform: save)
    }

    private func save() {
        if let number = Int(text.trimmed) { value = number.clamped(to: range) }
        text = String(value)
    }
}
