import AppKit
import SwiftUI

extension Notification.Name {
    /// Asks the script editor to wrap the selection in a cue.
    static let wrapCue = Notification.Name("SmartPrompter.wrapCue")
}

/// Plain-text script editor that highlights `$[cue]` notes in amber as you type.
struct ScriptEditor: NSViewRepresentable {
    @Binding var text: String

    static let fontSize: CGFloat = 17
    static let inset = NSSize(width: 12, height: 12)

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let tv = scroll.documentView as! NSTextView
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.textContainerInset = Self.inset
        tv.insertionPointColor = .white
        tv.typingAttributes = Coordinator.baseAttributes
        tv.delegate = context.coordinator
        tv.string = text
        context.coordinator.textView = tv
        context.coordinator.highlight()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? NSTextView, tv.string != text else { return }
        tv.string = text
        context.coordinator.highlight()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        weak var textView: NSTextView?
        private var observer: NSObjectProtocol?

        static let amber = NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.32, alpha: 1)
        static var baseAttributes: [NSAttributedString.Key: Any] {
            let para = NSMutableParagraphStyle()
            para.lineSpacing = 4
            return [.font: NSFont.systemFont(ofSize: ScriptEditor.fontSize),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.92),
                    .paragraphStyle: para]
        }

        init(text: Binding<String>) {
            self.text = text
            super.init()
            observer = NotificationCenter.default.addObserver(forName: .wrapCue, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wrapSelection() }
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            text.wrappedValue = tv.string
            highlight()
        }

        /// Recolors the whole text: cues get an amber tint and their markers fade back.
        func highlight() {
            guard let tv = textView, let storage = tv.textStorage else { return }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes(Self.baseAttributes, range: full)
            for m in Cues.marker.matches(in: storage.string, range: full) {
                storage.addAttributes([
                    .foregroundColor: Self.amber,
                    .backgroundColor: Self.amber.withAlphaComponent(0.13),
                    .font: NSFont.systemFont(ofSize: ScriptEditor.fontSize, weight: .semibold),
                ], range: m.range)
                // Dim the $[ and ] markers so the note itself reads first.
                let open = NSRange(location: m.range.location, length: 2)
                let close = NSRange(location: NSMaxRange(m.range) - 1, length: 1)
                for r in [open, close] {
                    storage.addAttribute(.foregroundColor, value: Self.amber.withAlphaComponent(0.45), range: r)
                }
            }
            storage.endEditing()
            tv.typingAttributes = Self.baseAttributes
        }

        /// Wraps the selection in `$[ ]`, or inserts an empty cue at the cursor.
        func wrapSelection() {
            guard let tv = textView, tv.window != nil else { return }
            let r = tv.selectedRange()
            let selected = (tv.string as NSString).substring(with: r)
            let replacement = "$[\(selected)]"
            guard tv.shouldChangeText(in: r, replacementString: replacement) else { return }
            tv.replaceCharacters(in: r, with: replacement)
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: r.location + 2, length: (selected as NSString).length))
            tv.window?.makeFirstResponder(tv)
        }
    }
}
