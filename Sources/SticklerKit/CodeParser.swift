import Foundation

/// Finds Markdown-style code in a note: fenced blocks between ``` lines, and inline `code`.
/// The text is stored as-is; this only decides how it is displayed.
public enum CodeParser {
    /// Whether the paragraph is a fence line: optional indentation, then ``` and an optional
    /// language name.
    public static func isFence(_ s: NSString, _ prefix: LinePrefix) -> Bool {
        guard prefix.marker == nil else { return false }
        let content = s.substring(with: prefix.contentRange)
        guard content.hasPrefix("```") else { return false }
        return content.dropFirst(3).allSatisfy { $0.isLetter || $0.isNumber || "+-#_.".contains($0) }
    }

    /// Paragraph ranges of every complete fenced block, each running from its opening fence
    /// through its closing fence. A fence with no closing partner is plain text.
    public static func fencedBlocks(_ s: NSString) -> [NSRange] {
        var blocks: [NSRange] = []
        var open: Int?
        var loc = 0
        while loc < s.length {
            let para = s.paragraphRange(for: NSRange(location: loc, length: 0))
            if isFence(s, LineParser.parse(s, paragraphRange: para)) {
                if let start = open {
                    blocks.append(NSRange(location: start, length: NSMaxRange(para) - start))
                    open = nil
                } else {
                    open = para.location
                }
            }
            loc = NSMaxRange(para)
        }
        return blocks
    }

    /// Inline code spans in `range` (one paragraph's text), backticks included. A run of n
    /// backticks is closed by the next run of exactly n; a run with no partner is literal.
    public static func inlineSpans(_ s: NSString, in range: NSRange) -> [NSRange] {
        var runs: [NSRange] = []
        var i = range.location
        let end = NSMaxRange(range)
        while i < end {
            guard s.character(at: i) == 0x60 else { i += 1; continue }
            var j = i
            while j < end, s.character(at: j) == 0x60 { j += 1 }
            runs.append(NSRange(location: i, length: j - i))
            i = j
        }
        var spans: [NSRange] = []
        var k = 0
        while k < runs.count {
            if let close = runs[(k + 1)...].firstIndex(where: { $0.length == runs[k].length }) {
                spans.append(NSRange(location: runs[k].location, length: NSMaxRange(runs[close]) - runs[k].location))
                k = close + 1
            } else {
                k += 1
            }
        }
        return spans
    }
}
