import AppKit
import SwiftUI

/// The alt text field of an attachment. A SwiftUI `TextField` updates its value
/// neither after undo nor during a conversion, and setting the value ends the
/// conversion, so the draft and the post could differ from the screen.
struct AltTextField: NSViewRepresentable {
    @Binding var text: String
    var font: NSFont
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBezeled = true
        field.bezelStyle = .squareBezel
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.cell?.usesSingleLineMode = false
        field.placeholderString = "代替テキスト"
        field.delegate = context.coordinator
        field.onText = { [weak coordinator = context.coordinator] value in
            guard let coordinator, coordinator.parent.text != value else { return }
            coordinator.parent.text = value
        }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        let editor = field.currentEditor() as? NSTextView
        guard editor?.hasMarkedText() != true else { return }
        if field.font != font { field.font = font }
        guard (editor?.string ?? field.stringValue) != text else { return }
        // Setting stringValue during editing can reset the shared field editor.
        if let editor { editor.string = text }
        else { field.stringValue = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Field, context: Context) -> CGSize? {
        CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: nsView.intrinsicContentSize.height)
    }

    final class Field: NSTextField {
        let observation = TextStorageObservation()
        var onText: ((String) -> Void)?

        override func becomeFirstResponder() -> Bool {
            let result = super.becomeFirstResponder()
            if result, let editor = currentEditor() as? NSTextView {
                editor.inlinePredictionType = .no
                // The window shares one editor among its fields and empties it in between.
                observation.onChange = { [weak self, weak editor] in
                    guard let self, let editor, self.currentEditor() === editor else { return }
                    self.onText?(editor.string)
                }
                observation.observe(editor.textStorage)
            }
            return result
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AltTextField
        init(_ parent: AltTextField) { self.parent = parent }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            if !textView.hasMarkedText() { parent.onCancel() }
            return true
        }
    }
}
