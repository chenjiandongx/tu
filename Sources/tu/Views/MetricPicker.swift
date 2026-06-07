import SwiftUI

struct MetricPicker: NSViewRepresentable {
    @Binding var selection: Metric

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton()
        button.isBordered = true
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: 12)
        button.lineBreakMode = .byTruncatingTail
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectionChanged)
        context.coordinator.button = button
        rebuildMenu(button)
        button.frame.size.width = max(button.frame.width, 110)
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.onSelect = { [self] metric in selection = metric }
        rebuildMenu(button)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func rebuildMenu(_ button: NSPopUpButton) {
        let menu = NSMenu()
        for metric in Metric.allCases {
            let item = NSMenuItem(title: metric.displayName, action: nil, keyEquivalent: "")
            item.representedObject = metric
            if metric == selection { item.state = .on }
            menu.addItem(item)
        }
        button.menu = menu
        if let idx = Metric.allCases.firstIndex(of: selection) {
            button.selectItem(at: idx)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var button: NSPopUpButton?
        var onSelect: ((Metric) -> Void)?

        @objc func selectionChanged() {
            guard let button, let item = button.selectedItem,
                  let metric = item.representedObject as? Metric else { return }
            onSelect?(metric)
        }
    }
}
