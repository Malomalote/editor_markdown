import AppKit
import SwiftUI

struct NativeMarkdownView: View {
    @Binding private var markdown: String
    private let editable: Bool
    private let fontSize: Double
    private let fontFamily: AppSettings.FontFamily

    @State private var attributedText: AttributedString
    @State private var lastMarkdown: String
    @State private var isApplyingExternalChange = false
    @State private var selection = AttributedTextSelection()
    @Environment(\.colorScheme) private var colorScheme

    init(markdown: Binding<String>, editable: Bool, fontSize: Double, fontFamily: AppSettings.FontFamily) {
        _markdown = markdown
        self.editable = editable
        self.fontSize = fontSize
        self.fontFamily = fontFamily
        let initial = markdown.wrappedValue
        _attributedText = State(initialValue: MarkdownAttributedCodec.decode(initial, fontFamily: fontFamily, fontSize: fontSize))
        _lastMarkdown = State(initialValue: initial)
    }

    var body: some View {
        Group {
            if editable {
                TextEditor(text: $attributedText, selection: $selection)
                    .textInputFormattingControlVisibility(.hidden, for: .accessoryBar)
                    .padding(.horizontal, 36)
                    .padding(.vertical, 28)
                    .onChange(of: attributedText) { _, newValue in
                        guard !isApplyingExternalChange else { return }
                        let encoded = MarkdownAttributedCodec.encode(newValue)
                        lastMarkdown = encoded
                        if markdown != encoded { markdown = encoded }
                    }
            } else {
                NativeMarkdownPreview(attributedText: attributedText, colorScheme: colorScheme, fontSize: fontSize, fontFamily: fontFamily)
            }
        }
        .font(fontFamily.swiftUIFont(size: fontSize))
        .onChange(of: markdown) { _, newValue in
            guard newValue != lastMarkdown else { return }
            isApplyingExternalChange = true
            attributedText = MarkdownAttributedCodec.decode(newValue, fontFamily: fontFamily, fontSize: fontSize)
            lastMarkdown = newValue
            DispatchQueue.main.async { isApplyingExternalChange = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .navigateToHeading)) { note in
            guard editable, let index = note.object as? Int,
                  let range = MarkdownAttributedCodec.headingRange(in: attributedText, at: index) else { return }
            selection = AttributedTextSelection(range: range)
            scrollVisualEditor(to: range)
        }
        .onReceive(NotificationCenter.default.publisher(for: .markdownFormat)) { note in
            guard editable, let raw = note.object as? String, let action = MarkdownAction(rawValue: raw) else { return }
            applyFormatting(action)
        }
        .onChange(of: fontFamily) { _, _ in refreshTypography() }
        .onChange(of: fontSize) { _, _ in refreshTypography() }
    }

    private func refreshTypography() {
        isApplyingExternalChange = true
        attributedText = MarkdownAttributedCodec.decode(markdown, fontFamily: fontFamily, fontSize: fontSize)
        lastMarkdown = markdown
        DispatchQueue.main.async { isApplyingExternalChange = false }
    }

    private func scrollVisualEditor(to range: Range<AttributedString.Index>) {
        let prefix = String(attributedText[..<range.lowerBound].characters)
        let selected = String(attributedText[range].characters)
        let nsRange = NSRange(location: prefix.utf16.count, length: selected.utf16.count)
        DispatchQueue.main.async {
            guard let root = NSApp.keyWindow?.contentView,
                  let editor = findEditableTextView(in: root) else { return }
            editor.setSelectedRange(nsRange)
            editor.scrollRangeToVisible(nsRange)
            editor.showFindIndicator(for: nsRange)
            editor.window?.makeFirstResponder(editor)
        }
    }

    private func findEditableTextView(in view: NSView) -> NSTextView? {
        if let textView = view as? NSTextView, textView.isEditable { return textView }
        for child in view.subviews {
            if let result = findEditableTextView(in: child) { return result }
        }
        return nil
    }

    private func applyFormatting(_ action: MarkdownAction) {
        if action.trimsOuterWhitespace, !trimInlineSelection() { return }
        switch action {
        case .bold: toggleInline(.stronglyEmphasized)
        case .italic: toggleInline(.emphasized)
        case .strike: toggleInline(.strikethrough)
        case .inlineCode: toggleInline(.code)
        case .highlight:
            attributedText.transformAttributes(in: &selection) { attributes in
                attributes.backgroundColor = .yellow.opacity(0.45)
            }
        case .link:
            attributedText.transformAttributes(in: &selection) { attributes in
                attributes.link = URL(string: "https://example.com")
                attributes.foregroundColor = .blue
                attributes.underlineStyle = .single
            }
        case .heading:
            applyBlock(.header(level: 2), font: .system(size: 24, weight: .bold))
        case .quote:
            applyBlock(.blockQuote, foreground: .secondary)
        case .codeBlock:
            applyBlock(.codeBlock(languageHint: nil), font: .system(.body, design: .monospaced))
        case .bulletList:
            applyList(ordered: false, task: false)
        case .numberedList:
            applyList(ordered: true, task: false)
        case .task:
            applyList(ordered: false, task: true)
        case .table:
            attributedText.replaceSelection(&selection, withCharacters: "| Columna 1 | Columna 2 |\n| --- | --- |\n| Valor | Valor |")
        case .footnote:
            attributedText.replaceSelection(&selection, withCharacters: "Texto[^1]\n\n[^1]: Nota al pie")
        }
        commitFormatting()
    }

    private func trimInlineSelection() -> Bool {
        switch selection.indices(in: attributedText) {
        case .insertionPoint:
            return true
        case .ranges(let rangeSet):
            guard let original = rangeSet.ranges.first,
                  let trimmed = MarkdownSelectionSanitizer.trimmedRange(in: attributedText, range: original) else { return false }
            selection = AttributedTextSelection(range: trimmed)
            return true
        }
    }

    private func toggleInline(_ intent: InlinePresentationIntent) {
        let active = selection.typingAttributes(in: attributedText).inlinePresentationIntent?.contains(intent) == true
        attributedText.transformAttributes(in: &selection) { attributes in
            var intents = attributes.inlinePresentationIntent ?? []
            if active { intents.remove(intent) } else { intents.insert(intent) }
            attributes.inlinePresentationIntent = intents.isEmpty ? nil : intents
        }
    }

    private func applyBlock(_ kind: PresentationIntent.Kind, font: Font? = nil, foreground: Color? = nil) {
        let identity = Int.random(in: 10_000...999_999)
        let intent = PresentationIntent(kind, identity: identity)
        attributedText.transformAttributes(in: &selection) { attributes in
            attributes.presentationIntent = intent
            if let font { attributes.font = font }
            if let foreground { attributes.foregroundColor = foreground }
        }
    }

    private func applyList(ordered: Bool, task: Bool) {
        let identity = Int.random(in: 10_000...999_990)
        let list = PresentationIntent(ordered ? .orderedList : .unorderedList, identity: identity)
        let item = PresentationIntent(.listItem(ordinal: 1), identity: identity + 1, parent: list)
        let paragraph = PresentationIntent(.paragraph, identity: identity + 2, parent: item)
        attributedText.transformAttributes(in: &selection) { attributes in
            attributes.presentationIntent = paragraph
        }
        if task {
            attributedText.replaceSelection(&selection, withCharacters: "[ ] Tarea")
        }
    }

    private func commitFormatting() {
        let encoded = MarkdownAttributedCodec.encode(attributedText)
        lastMarkdown = encoded
        if markdown != encoded { markdown = encoded }
        isApplyingExternalChange = true
        attributedText = MarkdownAttributedCodec.decode(encoded, fontFamily: fontFamily, fontSize: fontSize)
        selection = AttributedTextSelection()
        DispatchQueue.main.async { isApplyingExternalChange = false }
    }
}

private struct NativeMarkdownPreview: NSViewRepresentable {
    let attributedText: AttributedString
    let colorScheme: ColorScheme
    let fontSize: Double
    let fontFamily: AppSettings.FontFamily

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 52, height: 42)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.textStorage?.setAttributedString(displayAttributedString())
        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.observeNavigation()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        let selection = textView.selectedRange()
        textView.textStorage?.setAttributedString(displayAttributedString())
        if selection.location <= textView.string.utf16.count {
            textView.setSelectedRange(NSRange(location: selection.location, length: 0))
        }
    }

    private func displayAttributedString() -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: NSAttributedString(attributedText))
        let fullRange = NSRange(location: 0, length: result.length)
        result.enumerateAttribute(.font, in: fullRange) { value, range, _ in
            let existing = value as? NSFont
            let size = existing.map { Double($0.pointSize) } ?? fontSize
            let traits = existing?.fontDescriptor.symbolicTraits ?? []
            let weight: NSFont.Weight = traits.contains(.bold) ? .bold : .regular
            var replacement = traits.contains(.monoSpace)
                ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
                : fontFamily.nsFont(size: size, weight: weight)
            if traits.contains(.italic) {
                replacement = NSFontManager.shared.convert(replacement, toHaveTrait: .italicFontMask)
            }
            result.addAttribute(.font, value: replacement, range: range)
        }
        applyHeadingTypography(to: result)
        result.addAttribute(.foregroundColor, value: NSColor.labelColor, range: fullRange)
        result.enumerateAttribute(.link, in: fullRange) { value, range, _ in
            guard value != nil else { return }
            result.addAttributes([.foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue], range: range)
        }
        return result
    }

    private func applyHeadingTypography(to result: NSMutableAttributedString) {
        let scales: [Double] = [2.0, 1.6, 1.33, 1.2, 1.07, 1.0]
        for (intent, range) in attributedText.runs[\.presentationIntent] {
            guard let intent,
                  let level = intent.components.compactMap({ MarkdownAttributedCodec.headerLevel($0.kind) }).last else { continue }
            let prefix = String(attributedText[..<range.lowerBound].characters)
            let value = String(attributedText[range].characters)
            let nsRange = NSRange(location: prefix.utf16.count, length: value.utf16.count)
            guard NSMaxRange(nsRange) <= result.length else { continue }
            let size = fontSize * scales[min(max(level - 1, 0), scales.count - 1)]
            result.addAttributes([
                .font: fontFamily.nsFont(size: size, weight: .bold),
                .foregroundColor: NSColor.labelColor
            ], range: nsRange)
        }
    }

    final class Coordinator: NSObject {
        var parent: NativeMarkdownPreview
        weak var textView: NSTextView?
        private var observer: NSObjectProtocol?

        init(_ parent: NativeMarkdownPreview) { self.parent = parent }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }

        func observeNavigation() {
            observer = NotificationCenter.default.addObserver(forName: .navigateToHeading, object: nil, queue: .main) { [weak self] note in
                guard let self, let index = note.object as? Int,
                      let range = MarkdownAttributedCodec.headingRange(in: parent.attributedText, at: index),
                      let textView, textView.window?.isKeyWindow == true else { return }
                let prefix = String(parent.attributedText[..<range.lowerBound].characters)
                let selected = String(parent.attributedText[range].characters)
                let nsRange = NSRange(location: prefix.utf16.count, length: selected.utf16.count)
                textView.setSelectedRange(nsRange)
                textView.scrollRangeToVisible(nsRange)
                textView.showFindIndicator(for: nsRange)
            }
        }
    }
}

enum MarkdownAttributedCodec {
    static func decode(_ markdown: String, fontFamily: AppSettings.FontFamily = .system, fontSize: Double = 15) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        let highlightedMarkdown = replaceHighlightMarkers(in: markdown)
        let parsed = (try? AttributedString(markdown: highlightedMarkdown, options: options)) ?? AttributedString(highlightedMarkdown)
        var result = expandBlocks(in: parsed)
        applyHighlights(in: &result)
        styleBlocks(in: &result, fontFamily: fontFamily, fontSize: fontSize)
        return result
    }

    static func encode(_ attributed: AttributedString) -> String {
        var blocks: [(text: String, isListItem: Bool)] = []

        for (intent, range) in attributed.runs[\.presentationIntent] {
            let components = intent?.components.map(\.kind) ?? []
            let codeBlock = components.contains(where: isCodeBlock)
            let content = encodeInline(attributed[range], includeHighlights: !codeBlock).trimmingCharacters(in: .newlines)
            guard !content.isEmpty else { continue }
            guard intent != nil else {
                blocks.append((content, false))
                continue
            }

            if let level = components.compactMap(headerLevel).last {
                blocks.append((String(repeating: "#", count: level) + " " + content, false))
            } else if components.contains(where: isCodeBlock) {
                blocks.append(("```\n\(content)\n```", false))
            } else if components.contains(where: isBlockQuote) {
                blocks.append((content.components(separatedBy: .newlines).map { "> \($0)" }.joined(separator: "\n"), false))
            } else if let ordinal = components.compactMap(listOrdinal).last {
                let ordered = components.contains(where: isOrderedList)
                let visualPrefix = ordered ? "\(ordinal). " : "• "
                let cleanContent = content.hasPrefix(visualPrefix) ? String(content.dropFirst(visualPrefix.count)) : content
                blocks.append(((ordered ? "\(ordinal). " : "- ") + cleanContent, true))
            } else if components.contains(where: isThematicBreak) {
                blocks.append(("---", false))
            } else {
                blocks.append((content, false))
            }
        }

        if blocks.isEmpty {
            return String(attributed.characters)
        }
        var result = ""
        for (index, block) in blocks.enumerated() {
            if index > 0 {
                result += blocks[index - 1].isListItem && block.isListItem ? "\n" : "\n\n"
            }
            result += block.text
        }
        return result + "\n"
    }

    static func headingRange(in attributed: AttributedString, at index: Int) -> Range<AttributedString.Index>? {
        var current = 0
        for (intent, range) in attributed.runs[\.presentationIntent] {
            guard let intent, intent.components.contains(where: { headerLevel($0.kind) != nil }) else { continue }
            if current == index { return range }
            current += 1
        }
        return nil
    }

    private static func expandBlocks(in parsed: AttributedString) -> AttributedString {
        let blocks = Array(parsed.runs[\.presentationIntent])
        guard !blocks.isEmpty else { return parsed }
        var result = AttributedString()

        for index in blocks.indices {
            let (intent, range) = blocks[index]
            let components = intent?.components.map(\.kind) ?? []
            let ordinal = components.compactMap(listOrdinal).last
            let isListItem = ordinal != nil

            if let ordinal {
                let ordered = components.contains(where: isOrderedList)
                var prefix = AttributedString(ordered ? "\(ordinal). " : "• ")
                prefix.presentationIntent = intent
                prefix.foregroundColor = .accentColor
                result += prefix
            }

            result += AttributedString(parsed[range])

            let nextIsListItem: Bool
            if index + 1 < blocks.count, let nextIntent = blocks[index + 1].0 {
                nextIsListItem = nextIntent.components.contains { listOrdinal($0.kind) != nil }
            } else {
                nextIsListItem = false
            }
            result += AttributedString(isListItem && nextIsListItem ? "\n" : "\n\n")
        }
        return result
    }

    private static func styleBlocks(in attributed: inout AttributedString, fontFamily: AppSettings.FontFamily, fontSize: Double) {
        for (intent, range) in attributed.runs[\.presentationIntent] {
            guard let intent else { continue }
            let components = intent.components.map(\.kind)
            if let level = components.compactMap(headerLevel).last {
                let scales: [Double] = [2.0, 1.6, 1.33, 1.2, 1.07, 1.0]
                let size = fontSize * scales[min(max(level - 1, 0), scales.count - 1)]
                attributed[range].font = fontFamily.swiftUIFont(size: size, weight: .bold)
                attributed[range].foregroundColor = .primary
            } else if components.contains(where: isCodeBlock) {
                attributed[range].font = .system(.body, design: .monospaced)
                attributed[range].backgroundColor = Color.secondary.opacity(0.10)
            } else if components.contains(where: isBlockQuote) {
                attributed[range].foregroundColor = .secondary
            }
        }
    }

    private static func encodeInline(_ slice: AttributedSubstring, includeHighlights: Bool) -> String {
        var result = ""
        for run in slice.runs {
            var value = String(slice[run.range].characters)
            if let intents = run.inlinePresentationIntent {
                if intents.contains(.code) { value = "`\(value)`" }
                if intents.contains(.stronglyEmphasized) { value = "**\(value)**" }
                if intents.contains(.emphasized) { value = "*\(value)*" }
                if intents.contains(.strikethrough) { value = "~~\(value)~~" }
            }
            if let link = run.link { value = "[\(value)](\(link.absoluteString))" }
            if includeHighlights, run.backgroundColor != nil { value = "==\(value)==" }
            result += value
        }
        return result
    }

    private static func replaceHighlightMarkers(in markdown: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"==([^=\n]+)=="#) else { return markdown }
        let range = NSRange(markdown.startIndex..., in: markdown)
        return regex.stringByReplacingMatches(in: markdown, range: range, withTemplate: "\u{E000}$1\u{E001}")
    }

    private static func applyHighlights(in attributed: inout AttributedString) {
        let startMarker: Character = "\u{E000}"
        let endMarker: Character = "\u{E001}"
        while let start = attributed.characters.firstIndex(of: startMarker) {
            let contentStart = attributed.characters.index(after: start)
            guard let end = attributed.characters[contentStart...].firstIndex(of: endMarker) else { break }
            attributed[contentStart..<end].backgroundColor = .yellow.opacity(0.45)
            let afterEnd = attributed.characters.index(after: end)
            attributed.removeSubrange(end..<afterEnd)
            guard let refreshedStart = attributed.characters.firstIndex(of: startMarker) else { break }
            let afterStart = attributed.characters.index(after: refreshedStart)
            attributed.removeSubrange(refreshedStart..<afterStart)
        }
    }

    nonisolated static func headerLevel(_ kind: PresentationIntent.Kind) -> Int? {
        if case .header(let level) = kind { return level }
        return nil
    }

    nonisolated private static func listOrdinal(_ kind: PresentationIntent.Kind) -> Int? {
        if case .listItem(let ordinal) = kind { return ordinal }
        return nil
    }

    nonisolated private static func isOrderedList(_ kind: PresentationIntent.Kind) -> Bool {
        if case .orderedList = kind { return true }
        return false
    }

    nonisolated private static func isCodeBlock(_ kind: PresentationIntent.Kind) -> Bool {
        if case .codeBlock = kind { return true }
        return false
    }

    nonisolated private static func isBlockQuote(_ kind: PresentationIntent.Kind) -> Bool {
        if case .blockQuote = kind { return true }
        return false
    }

    nonisolated private static func isThematicBreak(_ kind: PresentationIntent.Kind) -> Bool {
        if case .thematicBreak = kind { return true }
        return false
    }
}
