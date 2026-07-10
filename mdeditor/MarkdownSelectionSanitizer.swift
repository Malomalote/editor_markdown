import Foundation

enum MarkdownSelectionSanitizer {
    struct Parts: Equatable {
        let leading: String
        let core: String
        let trailing: String
    }

    static func parts(of value: String) -> Parts {
        let leading = String(value.prefix { $0.isWhitespace })
        let trailing = String(value.reversed().prefix { $0.isWhitespace }.reversed())
        let coreStart = value.index(value.startIndex, offsetBy: leading.count)
        let coreEnd = value.index(value.endIndex, offsetBy: -trailing.count)
        let core = coreStart <= coreEnd ? String(value[coreStart..<coreEnd]) : ""
        return Parts(leading: leading, core: core, trailing: trailing)
    }

    static func trimmedRange(
        in text: AttributedString,
        range: Range<AttributedString.Index>
    ) -> Range<AttributedString.Index>? {
        var lower = range.lowerBound
        var upper = range.upperBound

        while lower < upper, text.characters[lower].isWhitespace {
            lower = text.characters.index(after: lower)
        }
        while lower < upper {
            let previous = text.characters.index(before: upper)
            guard text.characters[previous].isWhitespace else { break }
            upper = previous
        }
        return lower < upper ? lower..<upper : nil
    }
}
