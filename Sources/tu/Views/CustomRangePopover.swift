import SwiftUI

struct CustomRangePopover: View {
    enum Mode: Hashable {
        case from, to
    }

    let onApply: (Date, Date) -> Void
    let onCancel: () -> Void

    @State private var start: Date
    @State private var end: Date
    @State private var mode: Mode = .from
    @State private var pickerDate: Date

    init(initialStart: Date, initialEnd: Date, onApply: @escaping (Date, Date) -> Void, onCancel: @escaping () -> Void) {
        self.onApply = onApply
        self.onCancel = onCancel
        _start = State(initialValue: initialStart)
        _end = State(initialValue: initialEnd)
        _pickerDate = State(initialValue: initialStart)
    }

    private var isValid: Bool { start <= end }

    private static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    var body: some View {
        VStack(spacing: 10) {
            Text("Custom Range")
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)

            // Segmented control picks which bound the calendar edits.
            // Avoids needing two stacked graphical calendars (compact layout).
            Picker("Editing", selection: $mode) {
                Text("From: \(Self.displayFormatter.string(from: start))").tag(Mode.from)
                Text("To: \(Self.displayFormatter.string(from: end))").tag(Mode.to)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: mode) { _, newMode in
                pickerDate = newMode == .from ? start : end
            }

            // Graphical style renders the calendar inline. The compact style's
            // calendar popup is itself an NSPopover, and nesting that inside
            // this SwiftUI .popover destabilizes AppKit (crash on month nav).
            DatePicker("", selection: $pickerDate, displayedComponents: [.date])
                .datePickerStyle(.graphical)
                .labelsHidden()
                .onChange(of: pickerDate) { _, newDate in
                    switch mode {
                    case .from: start = newDate
                    case .to: end = newDate
                    }
                }

            HStack {
                Button("Cancel") { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Apply") { onApply(start, end) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!isValid)
            }
        }
    }
}
