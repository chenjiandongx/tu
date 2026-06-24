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
        // Eager frame bump suppresses the first-pass intrinsic-size collapse before
        // the autolayout constraint below takes effect. Without it the pickers
        // jitter on first popover open and on tab switch.
        button.frame.size.width = max(button.frame.size.width, minWidth)
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: minWidth).isActive = true
        return button
    }
}
