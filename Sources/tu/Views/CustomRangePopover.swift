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
        VStack(spacing: 12) {
            Text("Custom Range")
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("From")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    DatePicker("", selection: $start, in: ...end, displayedComponents: [.date])
                        .labelsHidden()
                }

                Image(systemName: "arrow.right")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 14)

                VStack(alignment: .leading, spacing: 4) {
                    Text("To")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    DatePicker("", selection: $end, in: start..., displayedComponents: [.date])
                        .labelsHidden()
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
