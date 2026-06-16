import SwiftUI

struct CustomRangePopover: View {
    let onApply: (Date, Date) -> Void
    let onCancel: () -> Void

    @State private var start: Date
    @State private var end: Date

    init(initialStart: Date, initialEnd: Date, onApply: @escaping (Date, Date) -> Void, onCancel: @escaping () -> Void) {
        self.onApply = onApply
        self.onCancel = onCancel
        _start = State(initialValue: initialStart)
        _end = State(initialValue: initialEnd)
    }

    private var isValid: Bool { start <= end }

    var body: some View {
        VStack(spacing: 10) {
            Text("Custom Range")
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)

            // Graphical style renders the calendar inline. The compact style's
            // calendar popup is itself an NSPopover, and nesting that inside
            // this SwiftUI .popover destabilizes AppKit (crash on month nav).
            VStack(spacing: 6) {
                Text("From")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                DatePicker("", selection: $start, displayedComponents: [.date])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
            }

            VStack(spacing: 6) {
                Text("To")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                DatePicker("", selection: $end, displayedComponents: [.date])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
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
