import SwiftUI
import AppKit

// NSButton (not NSPopUpButton) so we can host a multi-select checkbox popover
// without NSMenu's auto-close-on-click behavior. Bezel/controlSize match
// AgentPicker exactly so the toolbar doesn't jitter when switching tabs.
struct ModelPicker: NSViewRepresentable {
    let models: [(normalized: String, friendly: String)]
    @Binding var selection: Set<String>

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton()
        button.isBordered = true
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: 12)
        button.lineBreakMode = .byTruncatingTail
        let icon = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        icon?.size = NSSize(width: 12, height: 12)
        button.image = icon
        button.imagePosition = .imageLeading
        button.imageScaling = .scaleNone
        button.alignment = .left
        button.title = summaryText
        button.target = context.coordinator
        button.action = #selector(Coordinator.buttonClicked)
        button.sendAction(on: [.leftMouseDown])
        context.coordinator.button = button
        context.coordinator.models = models
        context.coordinator.currentSelection = selection
        context.coordinator.onSelect = { newSelection in selection = newSelection }
        button.frame.size.width = max(button.frame.width, 120)
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.models = models
        context.coordinator.currentSelection = selection
        context.coordinator.onSelect = { newSelection in selection = newSelection }
        button.title = summaryText
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private var summaryText: String {
        Self.summaryText(selection: selection, models: models)
    }

    static func summaryText(selection: Set<String>, models: [(normalized: String, friendly: String)]) -> String {
        if selection.isEmpty { return "All models" }
        if selection.count == 1, let n = selection.first,
           let model = models.first(where: { $0.normalized == n }) {
            return model.friendly
        }
        return "\(selection.count) models"
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var button: NSButton?
        var models: [(normalized: String, friendly: String)] = []
        var currentSelection: Set<String> = []
        var onSelect: ((Set<String>) -> Void)?
        private var popover: NSPopover?

        @objc func buttonClicked() {
            guard let button else { return }
            if popover == nil {
                let pop = NSPopover()
                pop.behavior = .transient
                pop.contentSize = NSSize(width: 240, height: 300)
                popover = pop
            }
            let view = ModelPickerPanel(
                models: models,
                initialSelection: currentSelection,
                onChange: { [weak self] newSelection in
                    guard let self else { return }
                    self.currentSelection = newSelection
                    self.button?.title = ModelPicker.summaryText(
                        selection: newSelection, models: self.models
                    )
                    self.onSelect?(newSelection)
                }
            )
            popover?.contentViewController = NSHostingController(rootView: view)
            popover?.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
        }
    }
}

private struct ModelPickerPanel: View {
    let models: [(normalized: String, friendly: String)]
    let initialSelection: Set<String>
    let onChange: (Set<String>) -> Void

    @State private var selection: Set<String>

    init(
        models: [(normalized: String, friendly: String)],
        initialSelection: Set<String>,
        onChange: @escaping (Set<String>) -> Void
    ) {
        self.models = models
        self.initialSelection = initialSelection
        self.onChange = onChange
        _selection = State(initialValue: initialSelection)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button("Select All") {
                    selection = Set(models.map(\.normalized))
                    onChange(selection)
                }
                Button("Clear") {
                    selection = []
                    onChange(selection)
                }
                .disabled(selection.isEmpty)
                Spacer()
            }
            .padding(8)
            .font(.system(size: 11))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(models, id: \.normalized) { model in
                        Toggle(isOn: Binding(
                            get: { selection.contains(model.normalized) },
                            set: { isOn in
                                if isOn { selection.insert(model.normalized) }
                                else { selection.remove(model.normalized) }
                                onChange(selection)
                            }
                        )) {
                            Text(model.friendly)
                                .font(.system(size: 12))
                                .lineLimit(1)
                        }
                        .toggleStyle(.checkbox)
                        .padding(.leading, 6)
                        .padding(.trailing, 16)
                        .padding(.vertical, 4)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}
