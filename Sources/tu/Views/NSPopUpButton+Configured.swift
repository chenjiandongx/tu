import AppKit

extension NSPopUpButton {
    @MainActor
    static func makeConfigured(target: AnyObject, action: Selector, minWidth: CGFloat = 130) -> NSPopUpButton {
        let button = NSPopUpButton()
        button.isBordered = true
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: 12)
        button.lineBreakMode = .byTruncatingTail
        button.target = target
        button.action = action
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: minWidth).isActive = true
        return button
    }
}
