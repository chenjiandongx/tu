import AppKit
import Foundation
import SwiftUI
import Testing
@testable import tu

@Suite struct UsernameTextFieldTests {
    @Test @MainActor func textDidChangePublishesCurrentFieldValueAndBinding() {
        var text = ""
        let coordinator = UsernameTextField.Coordinator(
            text: Binding(get: { text }, set: { text = $0 })
        )
        let field = NSTextField(string: "alice")
        var captured: String?
        coordinator.onChange = { captured = $0 }

        coordinator.controlTextDidChange(Notification(
            name: NSControl.textDidChangeNotification,
            object: field
        ))

        #expect(captured == "alice")
        #expect(text == "alice")
    }

    @Test @MainActor func textDidEndEditingPublishesCurrentFieldValueAndBinding() {
        var text = ""
        let coordinator = UsernameTextField.Coordinator(
            text: Binding(get: { text }, set: { text = $0 })
        )
        let field = NSTextField(string: "bob")
        var captured: String?
        coordinator.onChange = { captured = $0 }

        coordinator.controlTextDidEndEditing(Notification(
            name: NSControl.textDidEndEditingNotification,
            object: field
        ))

        #expect(captured == "bob")
        #expect(text == "bob")
    }

    @Test @MainActor func returnKeyCommitsAndEndsEditing() {
        var text = ""
        let coordinator = UsernameTextField.Coordinator(
            text: Binding(get: { text }, set: { text = $0 })
        )
        let field = NSTextField(string: "carol")
        let textView = NSTextView()
        var captured: String?
        coordinator.onChange = { captured = $0 }

        let handled = coordinator.control(
            field,
            textView: textView,
            doCommandBy: #selector(NSResponder.insertNewline(_:))
        )

        #expect(handled)
        #expect(captured == "carol")
        #expect(text == "carol")
    }

    @Test @MainActor func clearsInitialWindowFocusWhenFieldWasAutoFocused() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 120), styleMask: [], backing: .buffered, defer: false)
        let field = UsernameNSTextField(string: "dave")
        window.contentView = NSView(frame: window.frame)
        window.contentView?.addSubview(field)

        #expect(window.makeFirstResponder(field))
        #expect(field.currentEditor() != nil)

        let cleared = field.clearInitialFocusIfNeeded()

        #expect(cleared)
        #expect(field.currentEditor() == nil)
    }

    @Test @MainActor func containerKeepsTextRenderingOnStandardTextField() {
        let container = UsernameTextFieldContainer(frame: NSRect(x: 0, y: 0, width: 220, height: 28))

        #expect(container.field.superview === container)
        #expect(container.field.cell.map { type(of: $0) == NSTextFieldCell.self } == true)
    }

    @Test @MainActor func representableUsesNativeRoundedTextFieldStyle() {
        let field = UsernameNSTextField(frame: .zero)
        field.stringValue = "erin"

        UsernameTextField.applyMacOSFieldStyle(to: field)

        #expect(field.isBezeled)
        #expect(!field.isBordered)
        #expect(field.bezelStyle == NSTextField.BezelStyle.roundedBezel)
        #expect(!field.drawsBackground)
        #expect(field.focusRingType == NSFocusRingType.default)
        #expect(field.font == NSFont.systemFont(ofSize: 13))
    }
}
