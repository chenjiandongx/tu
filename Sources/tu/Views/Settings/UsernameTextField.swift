import AppKit
import SwiftUI

struct UsernameTextField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let onChange: (String) -> Void

    func makeNSView(context: Context) -> UsernameTextFieldContainer {
        let container = UsernameTextFieldContainer()
        let field = container.field
        field.stringValue = text
        field.placeholderString = placeholder
        Self.applyMacOSFieldStyle(to: field)
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.textFieldAction(_:))
        context.coordinator.onChange = onChange
        return container
    }

    func updateNSView(_ container: UsernameTextFieldContainer, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onChange = onChange
        let field = container.field
        if field.stringValue != text {
            field.stringValue = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    static func applyMacOSFieldStyle(to field: NSTextField) {
        field.isBordered = false
        field.bezelStyle = .roundedBezel
        field.isBezeled = true
        field.drawsBackground = false
        field.focusRingType = .default
        field.controlSize = .regular
        field.font = .systemFont(ofSize: 13)
        field.textColor = .labelColor
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var onChange: ((String) -> Void)?

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            publish(notification)
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            publish(notification)
        }

        @objc func textFieldAction(_ sender: NSTextField) {
            publish(sender)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)) else {
                return false
            }
            publish(control)
            control.window?.makeFirstResponder(nil)
            return true
        }

        private func publish(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            publish(field)
        }

        private func publish(_ control: NSControl) {
            guard let field = control as? NSTextField else { return }
            let value = field.stringValue
            if text.wrappedValue != value {
                text.wrappedValue = value
            }
            onChange?(value)
        }
    }
}

final class UsernameTextFieldContainer: NSView {
    let field = UsernameNSTextField(frame: .zero)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)

        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor),
            field.trailingAnchor.constraint(equalTo: trailingAnchor),
            field.topAnchor.constraint(equalTo: topAnchor),
            field.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
}

@MainActor
final class UsernameNSTextField: NSTextField {
    private var didScheduleInitialFocusClear = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !didScheduleInitialFocusClear else { return }
        didScheduleInitialFocusClear = true

        DispatchQueue.main.async { [weak self] in
            self?.clearInitialFocusIfNeeded()
        }
    }

    @discardableResult
    func clearInitialFocusIfNeeded() -> Bool {
        guard let window else { return false }
        let firstResponder = window.firstResponder
        guard firstResponder === self || firstResponder === currentEditor() else {
            return false
        }
        window.makeFirstResponder(nil)
        return true
    }
}
