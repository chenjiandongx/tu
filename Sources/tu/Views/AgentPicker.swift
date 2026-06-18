import SwiftUI

struct AgentPicker: NSViewRepresentable {
    let agents: [Agent]
    @Binding var selection: AgentFilter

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
        button.frame.size.width = max(button.frame.width, 120)
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.onSelect = { [self] filter in selection = filter }
        rebuildMenu(button)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func rebuildMenu(_ button: NSPopUpButton) {
        let menu = NSMenu()
        menu.minimumWidth = 120

        let allItem = NSMenuItem(title: "All", action: nil, keyEquivalent: "")
        let allIcon = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        allIcon?.size = NSSize(width: 12, height: 12)
        allItem.image = allIcon
        allItem.representedObject = AgentFilter.all
        if selection == .all { allItem.state = .on }
        menu.addItem(allItem)

        menu.addItem(NSMenuItem.separator())

        for agent in agents {
            let item = NSMenuItem(title: agent.displayName, action: nil, keyEquivalent: "")
            let icon = AgentIcon.images[agent] ?? NSImage(systemSymbolName: agent.icon, accessibilityDescription: nil)
            icon?.size = NSSize(width: 12, height: 12)
            item.image = icon
            item.representedObject = AgentFilter.agent(agent)
            if case .agent(let a) = selection, a == agent { item.state = .on }
            menu.addItem(item)
        }

        button.menu = menu
        let selectedIndex: Int
        switch selection {
        case .all: selectedIndex = 0
        case .agent(let a): selectedIndex = (agents.firstIndex(of: a).map { $0 + 2 }) ?? 0
        }
        button.selectItem(at: selectedIndex)
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var button: NSPopUpButton?
        var onSelect: ((AgentFilter) -> Void)?

        @objc func selectionChanged() {
            guard let button, let item = button.selectedItem,
                  let filter = item.representedObject as? AgentFilter else { return }
            onSelect?(filter)
        }
    }
}
