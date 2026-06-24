import SwiftUI

struct TimeRangePicker: NSViewRepresentable {
    @Binding var selection: TimeRange
    var onChooseCustom: () -> Void

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton.makeConfigured(
            target: context.coordinator,
            action: #selector(Coordinator.selectionChanged)
        )
        context.coordinator.button = button
        context.coordinator.onSelect = { [self] range in selection = range }
        context.coordinator.onChooseCustom = { [self] in onChooseCustom() }
        rebuildMenu(button)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.onSelect = { [self] range in selection = range }
        context.coordinator.onChooseCustom = { [self] in onChooseCustom() }
        rebuildMenu(button)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func rebuildMenu(_ button: NSPopUpButton) {
        let menu = NSMenu()
        for preset in TimeRange.presets {
            let item = NSMenuItem(title: preset.displayName, action: nil, keyEquivalent: "")
            item.representedObject = preset
            item.state = (selection == preset) ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem.separator())
        let customItem = NSMenuItem(title: "Custom…", action: nil, keyEquivalent: "")
        if case .custom = selection { customItem.state = .on }
        menu.addItem(customItem)
        button.menu = menu

        if case .custom = selection {
            button.selectItem(at: timeRangeCustomItemIndex)
            // Override the visible title since the menu item is just "Custom…"
            button.title = selection.displayName
        } else if let idx = TimeRange.presets.firstIndex(of: selection) {
            button.selectItem(at: idx)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var button: NSPopUpButton?
        var onSelect: ((TimeRange) -> Void)?
        var onChooseCustom: (() -> Void)?

        @objc func selectionChanged() {
            guard let button else { return }
            let idx = button.indexOfSelectedItem
            if idx == timeRangeCustomItemIndex {
                // Don't mutate selection; let the parent's updateNSView
                // restore the previous item via the rebuild above.
                onChooseCustom?()
            } else if idx >= 0 && idx < TimeRange.presets.count {
                onSelect?(TimeRange.presets[idx])
            }
        }
    }
}
