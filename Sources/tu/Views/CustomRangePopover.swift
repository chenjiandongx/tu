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

    init(initialStart: Date, initialEnd: Date, onApply: @escaping (Date, Date) -> Void, onCancel: @escaping () -> Void) {
        self.onApply = onApply
        self.onCancel = onCancel
        _start = State(initialValue: initialStart)
        _end = State(initialValue: initialEnd)
    }

    private var isValid: Bool { start <= end }

    // The opposite bound is what we want to highlight in the calendar:
    // editing To → show From marked; editing From → show To marked.
    private var markedDate: Date? {
        switch mode {
        case .from: return end
        case .to: return start
        }
    }

    // Calendar edits whichever bound is currently active; no separate
    // pickerDate state needed (and no onChange bridge to keep it in sync).
    private var activeBound: Binding<Date> {
        Binding(
            get: { mode == .from ? start : end },
            set: { newValue in
                if mode == .from { start = newValue } else { end = newValue }
            }
        )
    }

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

            Picker("Editing", selection: $mode) {
                Text("From: \(Self.displayFormatter.string(from: start))").tag(Mode.from)
                Text("To: \(Self.displayFormatter.string(from: end))").tag(Mode.to)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            CustomCalendar(selection: activeBound, markedDate: markedDate)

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
