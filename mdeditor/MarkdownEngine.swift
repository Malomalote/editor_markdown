import Foundation

enum MarkdownEngine {
    static func documentHTML(
        from markdown: String,
        theme: AppSettings.Theme,
        fontSize: Double,
        fontFamily: AppSettings.FontFamily = .system,
        customCSS: String = "",
        editable: Bool = false
    ) -> String {
        let content = render(markdown)
        let palette = palette(for: theme)
        let editableAttributes = editable ? " contenteditable=\"true\" spellcheck=\"true\"" : ""
        let bridge = editable ? visualEditorScript : ""
        let systemDarkPalette = theme == .system ? """
        @media (prefers-color-scheme: dark) {
          :root { --bg: #181a1f; --fg: #f1f3f5; --muted: #a7adb5; --accent: #78a9ff; --code: #24272e; --border: #3a3e47; }
        }
        """ : ""
        return """
        <!doctype html>
        <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
        <style>
        :root { color-scheme: light dark; --bg: \(palette.background); --fg: \(palette.foreground); --muted: \(palette.muted); --accent: \(palette.accent); --code: \(palette.code); --border: \(palette.border); }
        * { box-sizing: border-box; }
        html, body { min-height: 100%; margin: 0; background: var(--bg); color: var(--fg); }
        body { max-width: 860px; margin: 0 auto; padding: 42px 52px 100px; font: \(fontSize)px/1.72 \(fontFamily.cssStack); outline: none; }
        h1,h2,h3,h4,h5,h6 { line-height: 1.22; margin: 1.4em 0 .55em; letter-spacing: -.018em; }
        h1 { font-size: 2.25em; border-bottom: 1px solid var(--border); padding-bottom: .28em; }
        h2 { font-size: 1.65em; border-bottom: 1px solid var(--border); padding-bottom: .2em; }
        h3 { font-size: 1.3em; } p { margin: .8em 0; }
        a { color: var(--accent); text-decoration-thickness: .08em; text-underline-offset: .15em; }
        blockquote { color: var(--muted); border-left: 4px solid var(--accent); margin: 1em 0; padding: .15em 1em; background: color-mix(in srgb, var(--accent) 7%, transparent); }
        code { font: .9em "SFMono-Regular", Menlo, monospace; background: var(--code); border-radius: 5px; padding: .15em .35em; }
        pre { overflow: auto; background: var(--code); border: 1px solid var(--border); border-radius: 10px; padding: 1em 1.15em; }
        pre code { padding: 0; background: transparent; }
        table { border-collapse: collapse; width: 100%; margin: 1em 0; }
        th, td { border: 1px solid var(--border); padding: .5em .7em; text-align: left; }
        th { background: var(--code); } hr { border: 0; border-top: 1px solid var(--border); margin: 2em 0; }
        mark { background: #ffd95a88; color: inherit; border-radius: 3px; padding: 0 .12em; }
        .callout { border: 1px solid var(--border); border-left: 4px solid var(--accent); border-radius: 8px; padding: .7em 1em; margin: 1em 0; }
        .callout-title { font-weight: 700; text-transform: capitalize; }
        .math { font-family: Georgia, serif; font-style: italic; }
        .mermaid { white-space: pre-wrap; }
        .footnotes { color: var(--muted); font-size: .88em; }
        input[type=checkbox] { accent-color: var(--accent); }
        body[contenteditable=true]:empty:before { content: "Empieza a escribir…"; color: var(--muted); }
        @media print { body { max-width: none; padding: 0; } }
        \(systemDarkPalette)
        \(customCSS)
        </style></head><body\(editableAttributes)>\(content)\(bridge)</body></html>
        """
    }

    static func render(_ markdown: String) -> String {
        var lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var footnotes: [(String, String)] = []
        lines.removeAll { line in
            guard let match = line.firstMatch(of: /^\[\^([^\]]+)\]:\s*(.*)$/) else { return false }
            footnotes.append((String(match.1), String(match.2)))
            return true
        }

        var html: [String] = []
        var index = 0
        var headingIndex = 0
        while index < lines.count {
            let line = lines[index]
            if line.trimmingCharacters(in: .whitespaces).isEmpty { index += 1; continue }

            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                let fence = String(line.prefix(3))
                let language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                index += 1
                while index < lines.count && !lines[index].hasPrefix(fence) {
                    code.append(lines[index]); index += 1
                }
                let className = language == "mermaid" ? "mermaid" : "language-\(escapeAttribute(language))"
                html.append("<pre><code class=\"\(className)\">\(escape(code.joined(separator: "\n")))</code></pre>")
                index += 1; continue
            }

            if let heading = line.firstMatch(of: /^(#{1,6})\s+(.+)$/) {
                let level = heading.1.count
                html.append("<h\(level) id=\"heading-\(headingIndex)\">\(inline(String(heading.2)))</h\(level)>")
                headingIndex += 1
                index += 1; continue
            }

            if line.range(of: #"^\s*([-*_])(?:\s*\1){2,}\s*$"#, options: .regularExpression) != nil {
                html.append("<hr>"); index += 1; continue
            }

            if index + 1 < lines.count, line.contains("|"), isTableSeparator(lines[index + 1]) {
                let headers = tableCells(line)
                index += 2
                var rows: [[String]] = []
                while index < lines.count, lines[index].contains("|"), !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(tableCells(lines[index])); index += 1
                }
                let head = headers.map { "<th>\(inline($0))</th>" }.joined()
                let body = rows.map { row in "<tr>" + row.map { "<td>\(inline($0))</td>" }.joined() + "</tr>" }.joined()
                html.append("<table><thead><tr>\(head)</tr></thead><tbody>\(body)</tbody></table>")
                continue
            }

            if let callout = line.firstMatch(of: /^>\s*\[!([^\]]+)\]\s*(.*)$/) {
                var body = [String(callout.2)]
                index += 1
                while index < lines.count, lines[index].hasPrefix(">") {
                    body.append(lines[index].replacingOccurrences(of: #"^>\s?"#, with: "", options: .regularExpression)); index += 1
                }
                html.append("<aside class=\"callout\"><div class=\"callout-title\">\(escape(String(callout.1)))</div><div>\(inline(body.joined(separator: " ")))</div></aside>")
                continue
            }

            if line.hasPrefix(">") {
                var quote: [String] = []
                while index < lines.count, lines[index].hasPrefix(">") {
                    quote.append(lines[index].replacingOccurrences(of: #"^>\s?"#, with: "", options: .regularExpression)); index += 1
                }
                html.append("<blockquote>\(inline(quote.joined(separator: " ")))</blockquote>")
                continue
            }

            if listKind(line) != nil {
                let kind = listKind(line)!
                var items: [String] = []
                while index < lines.count, listKind(lines[index]) == kind {
                    var value = lines[index].replacingOccurrences(of: kind == "ol" ? #"^\s*\d+[.)]\s+"# : #"^\s*[-+*]\s+"#, with: "", options: .regularExpression)
                    var checkbox = ""
                    if let task = value.firstMatch(of: /^\[([ xX])\]\s+(.*)$/) {
                        checkbox = "<input type=\"checkbox\" disabled \(task.1 == " " ? "" : "checked")> "
                        value = String(task.2)
                    }
                    items.append("<li>\(checkbox)\(inline(value))</li>"); index += 1
                }
                html.append("<\(kind)>\(items.joined())</\(kind)>")
                continue
            }

            var paragraph = [line]
            index += 1
            while index < lines.count,
                  !lines[index].trimmingCharacters(in: .whitespaces).isEmpty,
                  !isBlockStart(lines[index], next: index + 1 < lines.count ? lines[index + 1] : nil) {
                paragraph.append(lines[index]); index += 1
            }
            html.append("<p>\(inline(paragraph.joined(separator: " ")))</p>")
        }

        if !footnotes.isEmpty {
            let items = footnotes.map { "<li id=\"fn-\(escapeAttribute($0.0))\">\(inline($0.1))</li>" }.joined()
            html.append("<section class=\"footnotes\"><hr><ol>\(items)</ol></section>")
        }
        return html.joined(separator: "\n")
    }

    private static func inline(_ source: String) -> String {
        var value = escape(source)
        value = replace(value, #"`([^`]+)`"#, "<code>$1</code>")
        value = replace(value, #"!\[([^\]]*)\]\(([^)]+)\)"#, "<span>🖼 $1</span>")
        value = replace(value, #"\[([^\]]+)\]\(([^)]+)\)"#, "<a href=\"$2\">$1</a>")
        value = replace(value, #"\[\[([^\]]+)\]\]"#, "<a href=\"$1.md\">$1</a>")
        value = replace(value, #"\*\*([^*]+)\*\*|__([^_]+)__"#, "<strong>$1$2</strong>")
        value = replace(value, #"~~([^~]+)~~"#, "<del>$1</del>")
        value = replace(value, #"==([^=]+)=="#, "<mark>$1</mark>")
        value = replace(value, #"(?<!\*)\*([^*]+)\*(?!\*)|(?<!_)_([^_]+)_(?!_)"#, "<em>$1$2</em>")
        value = replace(value, #"\$([^$]+)\$"#, "<span class=\"math\">$1</span>")
        value = replace(value, #"\[\^([^\]]+)\]"#, "<sup><a href=\"#fn-$1\">$1</a></sup>")
        return value
    }

    private static func replace(_ value: String, _ pattern: String, _ template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return value }
        return regex.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: template)
    }

    private static func listKind(_ line: String) -> String? {
        if line.range(of: #"^\s*[-+*]\s+"#, options: .regularExpression) != nil { return "ul" }
        if line.range(of: #"^\s*\d+[.)]\s+"#, options: .regularExpression) != nil { return "ol" }
        return nil
    }

    private static func isBlockStart(_ line: String, next: String?) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let beginsTable = line.contains("|") && next != nil && isTableSeparator(next!)
        return trimmed.hasPrefix("#") || trimmed.hasPrefix(">") || trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") || listKind(line) != nil || beginsTable
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        line.range(of: #"^\s*\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)+\|?\s*$"#, options: .regularExpression) != nil
    }

    private static func tableCells(_ line: String) -> [String] {
        line.trimmingCharacters(in: CharacterSet(charactersIn: " |"))
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttribute(_ value: String) -> String {
        escape(value).replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func palette(for theme: AppSettings.Theme) -> (background: String, foreground: String, muted: String, accent: String, code: String, border: String) {
        switch theme {
        case .system: return ("#ffffff", "#1d1d1f", "#6e747c", "#2563d9", "#f2f3f5", "#d9dce1")
        case .paper: return ("#ffffff", "#202124", "#687078", "#2463b6", "#f4f5f6", "#dfe2e5")
        case .midnight: return ("#11151c", "#e7edf5", "#9aa9ba", "#70a7ff", "#1b2330", "#344052")
        case .sepia: return ("#f6f0df", "#3e3528", "#796e5c", "#9b572e", "#ebe1cb", "#d7cbb3")
        }
    }

    private static let visualEditorScript = """
    <script>
    const md = node => {
      if (node.nodeType === Node.TEXT_NODE) return node.textContent;
      if (node.nodeType !== Node.ELEMENT_NODE) return '';
      const inner = () => Array.from(node.childNodes).map(md).join('');
      const tag = node.tagName.toLowerCase();
      if (/^h[1-6]$/.test(tag)) return '#'.repeat(Number(tag[1])) + ' ' + inner().trim() + '\\n\\n';
      if (tag === 'p' || tag === 'div') return inner().trim() + '\\n\\n';
      if (tag === 'strong' || tag === 'b') return '**' + inner() + '**';
      if (tag === 'em' || tag === 'i') return '*' + inner() + '*';
      if (tag === 'del' || tag === 's') return '~~' + inner() + '~~';
      if (tag === 'mark') return '==' + inner() + '==';
      if (tag === 'a') return '[' + inner() + '](' + (node.getAttribute('href') || '') + ')';
      if (tag === 'code' && node.parentElement?.tagName !== 'PRE') return '`' + inner() + '`';
      if (tag === 'pre') return '```' + (node.firstElementChild?.className || '').replace('language-','') + '\\n' + node.innerText + '\\n```\\n\\n';
      if (tag === 'blockquote') return inner().trim().split('\\n').map(x => '> ' + x).join('\\n') + '\\n\\n';
      if (tag === 'hr') return '---\\n\\n';
      if (tag === 'br') return '\\n';
      if (tag === 'ul' || tag === 'ol') return Array.from(node.children).map((li,i) => (tag === 'ul' ? '- ' : (i+1)+'. ') + md(li).trim()).join('\\n') + '\\n\\n';
      if (tag === 'li') { const box=node.querySelector(':scope > input[type=checkbox]'); return (box ? '['+(box.checked?'x':' ')+'] ' : '') + Array.from(node.childNodes).filter(n=>n!==box).map(md).join(''); }
      if (tag === 'table') { const rows=Array.from(node.rows).map(r=>Array.from(r.cells).map(c=>c.innerText.trim())); if(!rows.length)return ''; return '| '+rows[0].join(' | ')+' |\\n| '+rows[0].map(()=> '---').join(' | ')+' |\\n'+rows.slice(1).map(r=>'| '+r.join(' | ')+' |').join('\\n')+'\\n\\n'; }
      if (tag === 'script' || tag === 'style') return '';
      return inner();
    };
    let timer;
    document.body.addEventListener('input', () => { clearTimeout(timer); timer=setTimeout(() => window.webkit.messageHandlers.markdownChanged.postMessage(Array.from(document.body.childNodes).filter(n=>n.tagName!=='SCRIPT').map(md).join('').trimEnd()+'\\n'), 120); });
    document.body.addEventListener('click', e => { if(e.target.matches('input[type=checkbox]')) { e.target.toggleAttribute('checked', e.target.checked); document.body.dispatchEvent(new Event('input')); } });
    </script>
    """
}
