import AppKit
import SwiftUI

struct MarkdownTextEditor: NSViewRepresentable {
    @Binding var text: String
    var fontSize: Double
    var fontFamily: AppSettings.FontFamily
    var focusMode: Bool
    var typewriterMode: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        let editor = NSTextView()
        editor.delegate = context.coordinator
        editor.isRichText = false
        editor.importsGraphics = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = true
        editor.allowsUndo = true
        editor.usesFindBar = true
        editor.isIncrementalSearchingEnabled = true
        editor.textContainerInset = NSSize(width: 36, height: 34)
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        editor.autoresizingMask = [.width]
        editor.string = text
        scroll.documentView = editor
        context.coordinator.textView = editor
        context.coordinator.observeFormatting()
        context.coordinator.applyHighlighting()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? NSTextView else { return }
        if editor.string != text {
            let selection = editor.selectedRange()
            editor.string = text
            editor.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
            context.coordinator.applyHighlighting()
        }
        editor.font = fontFamily.nsFont(size: fontSize)
        editor.textContainerInset = NSSize(width: focusMode ? 80 : 36, height: focusMode ? 80 : 34)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownTextEditor
        weak var textView: NSTextView?
        private var observer: NSObjectProtocol?
        private var navigationObserver: NSObjectProtocol?
        private var isHighlighting = false

        init(_ parent: MarkdownTextEditor) { self.parent = parent }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            if let navigationObserver { NotificationCenter.default.removeObserver(navigationObserver) }
        }

        func observeFormatting() {
            observer = NotificationCenter.default.addObserver(forName: .markdownFormat, object: nil, queue: .main) { [weak self] note in
                guard let raw = note.object as? String, let action = MarkdownAction(rawValue: raw) else { return }
                self?.perform(action)
            }
            navigationObserver = NotificationCenter.default.addObserver(forName: .navigateToHeading, object: nil, queue: .main) { [weak self] note in
                guard let index = note.object as? Int else { return }
                self?.scrollToHeading(index)
            }
        }

        private func scrollToHeading(_ index: Int) {
            guard let editor = textView, editor.window?.isKeyWindow == true,
                  let regex = try? NSRegularExpression(pattern: #"(?m)^#{1,6}\s+.+$"#) else { return }
            let fullRange = NSRange(location: 0, length: (editor.string as NSString).length)
            let matches = regex.matches(in: editor.string, range: fullRange)
            guard matches.indices.contains(index) else { return }
            let headingRange = matches[index].range
            editor.setSelectedRange(headingRange)
            editor.scrollRangeToVisible(headingRange)
            editor.showFindIndicator(for: headingRange)
            editor.window?.makeFirstResponder(editor)
        }

        func textDidChange(_ notification: Notification) {
            guard !isHighlighting, let editor = textView else { return }
            parent.text = editor.string
            applyHighlighting()
            if parent.typewriterMode {
                editor.scrollRangeToVisible(editor.selectedRange())
            }
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            guard let replacementString else { return true }
            if replacementString == "\n", affectedCharRange.length == 0 {
                let ns = textView.string as NSString
                let lineRange = ns.lineRange(for: NSRange(location: affectedCharRange.location, length: 0))
                let line = ns.substring(with: NSRange(location: lineRange.location, length: max(0, affectedCharRange.location - lineRange.location)))
                if let prefix = continuationPrefix(for: line) {
                    DispatchQueue.main.async { [weak textView] in textView?.insertText(prefix, replacementRange: textView?.selectedRange() ?? .init()) }
                }
            }
            if affectedCharRange.length == 0, let closing = ["(": ")", "[": "]", "{": "}", "\"": "\"", "`": "`", "*": "*"].first(where: { $0.key == replacementString })?.value {
                textView.insertText(replacementString + closing, replacementRange: affectedCharRange)
                textView.setSelectedRange(NSRange(location: affectedCharRange.location + 1, length: 0))
                return false
            }
            return true
        }

        private func continuationPrefix(for line: String) -> String? {
            if let match = line.firstMatch(of: /^(\s*)([-+*])\s+(?:\[[ xX]\]\s+)?/) {
                let task = line.range(of: #"^\s*[-+*]\s+\[[ xX]\]\s+"#, options: .regularExpression) != nil
                return String(match.1) + String(match.2) + (task ? " [ ] " : " ")
            }
            if let match = line.firstMatch(of: /^(\s*)(\d+)[.)]\s+/), let number = Int(match.2) {
                return String(match.1) + "\(number + 1). "
            }
            return nil
        }

        func perform(_ action: MarkdownAction) {
            guard let editor = textView, editor.window?.isKeyWindow == true else { return }
            let range = editor.selectedRange()
            let selected = range.length > 0 ? (editor.string as NSString).substring(with: range) : "texto"
            let parts = action.trimsOuterWhitespace && range.length > 0
                ? MarkdownSelectionSanitizer.parts(of: selected)
                : MarkdownSelectionSanitizer.Parts(leading: "", core: selected, trailing: "")
            guard !action.trimsOuterWhitespace || range.length == 0 || !parts.core.isEmpty else { return }
            let replacement: String
            let selectOffset: Int
            switch action {
            case .bold: replacement = "\(parts.leading)**\(parts.core)**\(parts.trailing)"; selectOffset = parts.leading.utf16.count + 2
            case .italic: replacement = "\(parts.leading)*\(parts.core)*\(parts.trailing)"; selectOffset = parts.leading.utf16.count + 1
            case .strike: replacement = "\(parts.leading)~~\(parts.core)~~\(parts.trailing)"; selectOffset = parts.leading.utf16.count + 2
            case .highlight: replacement = "\(parts.leading)==\(parts.core)==\(parts.trailing)"; selectOffset = parts.leading.utf16.count + 2
            case .link: replacement = "\(parts.leading)[\(parts.core)](https://)\(parts.trailing)"; selectOffset = parts.leading.utf16.count + 1
            case .heading: replacement = "## \(selected)"; selectOffset = 3
            case .bulletList: replacement = selected.split(separator: "\n", omittingEmptySubsequences: false).map { "- \($0)" }.joined(separator: "\n"); selectOffset = 2
            case .numberedList: replacement = selected.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"); selectOffset = 3
            case .task: replacement = "- [ ] \(selected)"; selectOffset = 6
            case .quote: replacement = "> \(selected)"; selectOffset = 2
            case .inlineCode: replacement = "\(parts.leading)`\(parts.core)`\(parts.trailing)"; selectOffset = parts.leading.utf16.count + 1
            case .codeBlock: replacement = "```\n\(selected)\n```"; selectOffset = 4
            case .table: replacement = "| Columna 1 | Columna 2 |\n| --- | --- |\n| Valor | Valor |"; selectOffset = 2
            case .footnote: replacement = "\(selected)[^1]\n\n[^1]: Nota al pie"; selectOffset = selected.count
            }
            editor.insertText(replacement, replacementRange: range)
            if range.length == 0 {
                editor.setSelectedRange(NSRange(location: range.location + selectOffset, length: parts.core.utf16.count))
            }
        }

        func applyHighlighting() {
            guard let editor = textView, let storage = editor.textStorage else { return }
            isHighlighting = true
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes([
                .font: parent.fontFamily.nsFont(size: parent.fontSize),
                .foregroundColor: NSColor.textColor
            ], range: full)
            let styles: [(String, NSColor, NSFont.Weight)] = [
                (#"(?m)^#{1,6}\s.*$"#, .systemBlue, .semibold),
                (#"(?s)```.*?```|~~~.*?~~~"#, .systemOrange, .regular),
                (#"`[^`]+`"#, .systemOrange, .regular),
                (#"\*\*[^*]+\*\*|__[^_]+__"#, .systemPurple, .semibold),
                (#"\[[^\]]+\]\([^)]+\)"#, .systemTeal, .regular),
                (#"(?m)^\s*(?:[-+*]|\d+[.)])\s+"#, .systemPink, .semibold),
                (#"(?m)^>.*$"#, .secondaryLabelColor, .regular)
            ]
            for (pattern, color, weight) in styles {
                guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
                for match in regex.matches(in: editor.string, range: full) {
                    storage.addAttributes([.foregroundColor: color, .font: parent.fontFamily.nsFont(size: parent.fontSize, weight: weight)], range: match.range)
                }
            }
            storage.endEditing()
            isHighlighting = false
        }
    }
}
