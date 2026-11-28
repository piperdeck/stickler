import Foundation

/// Works out what every widget in a note shows. Each widget looks up or down the note,
/// paragraph by paragraph, to the end of the note or the first `:end` in the way.
enum WidgetEngine {
    struct Widget {
        var location: Int
        var kind: NoteWidget.Kind
        var direction: NoteWidget.Direction
        var count: NoteWidget.CountOptions = .words
        var math: NoteWidget.MathOptions = .init()
        var sum: NoteWidget.SumOptions = .init()
    }

    struct Results: Equatable {
        /// What each widget shows, by its location.
        var values: [Int: String] = [:]
        /// Numbers sums have seen, each with the location of every sum that saw it, in order.
        var highlights: [Highlight] = []
        /// Numbers in tables' cells that sums have seen, with the location of every sum that saw each.
        var tableHighlights: [TableSpot: [Int]] = [:]
        /// Answers to `… =` lines: the answer and the character it is drawn after.
        var answers: [Answer] = []
        /// The sums that added each answer up (rather than the numbers in its line), by the
        /// answer's location.
        var answerSums: [Int: [Int]] = [:]
        /// Every variable set in a math area, in the order they're set.
        var variables: [Variable] = []
        /// The numbers math works with, and the empty slots waiting for one, in order.
        var terms: [Term] = []
        /// The text each `:math` can see.
        var mathAreas: [NSRange] = []
    }

    /// A number a math line works with, or an empty slot (`□`) for one.
    struct Term: Equatable {
        var range: NSRange
        var isPlaceholder: Bool
    }

    struct Variable: Equatable {
        /// As first typed, with single spaces.
        var name: String
        var value: Double
        /// The start of the line that sets it.
        var line: Int
        /// The math area it belongs to.
        var area: NSRange

        var key: String { name.lowercased() }
    }

    /// A number in a table's cell: the table's location, the cell, and where in its text.
    struct TableSpot: Hashable {
        var table: Int
        var row: Int
        var column: Int
        var range: NSRange
    }

    struct Highlight: Equatable {
        var range: NSRange
        /// Where each sum that saw it is.
        var sums: [Int]
    }

    struct Answer: Equatable {
        var location: Int
        var text: String
        /// What it works out to; nil for `err`.
        var value: Double? = nil
        /// The line's content, which a sum that sees the answer adds up as just the answer.
        var line: NSRange = NSRange(location: NSNotFound, length: 0)
    }

    /// `tables` holds the text of each table's cells, by the table's location, for sums that
    /// look in tables.
    static func evaluate(_ s: NSString, widgets: [Widget], tables: [Int: [[String]]] = [:]) -> Results {
        var results = Results()
        guard !widgets.isEmpty else { return results }
        let sorted = widgets.sorted { $0.location < $1.location }
        let ends = sorted.filter { $0.kind == .end }.map(\.location)

        // Math first, so sums can add up its answers.
        for widget in sorted where widget.kind == .math {
            let range = sightline(of: widget, ends: ends, in: s)
            let area = MathArea.evaluate(s, range: range, options: widget.math)
            results.mathAreas.append(range)
            results.answers += area.answers
            results.variables += area.variables
            results.terms += area.terms
        }
        // Two math areas can see the same line.
        var answersSeen = Set<Int>()
        let answered = results.answers.filter { $0.value != nil && answersSeen.insert($0.location).inserted }

        let codeBlocks = sorted.contains { $0.kind == .sum } ? CodeParser.fencedBlocks(s) : []

        var seen: [NSRange: [Int]] = [:]
        var tableSeen: [TableSpot: [Int]] = [:]
        for widget in sorted {
            let range = sightline(of: widget, ends: ends, in: s)
            switch widget.kind {
            case .sum:
                let options = widget.sum
                var numbers: [Numbers.Found] = []
                var loc = range.location
                while loc < NSMaxRange(range) {
                    let para = s.paragraphRange(for: NSRange(location: loc, length: 0))
                    guard para.length > 0 else { break }
                    loc = NSMaxRange(para)
                    if options.ignoreCode, codeBlocks.contains(where: { NSLocationInRange(para.location, $0) }) { continue }
                    let prefix = LineParser.parse(s, paragraphRange: para)
                    // A math answer is a number at the end of its line, like any other.
                    let answer = answered.first { NSLocationInRange($0.location, para) }
                    var found = sumNumbers(in: s, line: prefix.contentRange, options: options, endsWithNumber: answer != nil)
                    for number in found { seen[number.range, default: []].append(widget.location) }
                    if let answer {
                        results.answerSums[answer.location, default: []].append(widget.location)
                        let value = answer.value ?? 0
                        let written = Numbers.format(value)
                        let decimals = written.firstIndex(of: ".").map { written.distance(from: $0, to: written.endIndex) - 1 } ?? 0
                        found.append(Numbers.Found(range: NSRange(location: answer.location, length: 0), value: value, decimals: decimals))
                    }
                    numbers += found
                }
                // Tables' cells, when the sum looks in them.
                if !options.ignoreTables {
                    for (location, rows) in tables where NSLocationInRange(location, range) {
                        for (r, row) in rows.enumerated() {
                            for (c, cell) in row.enumerated() {
                                let text = cell as NSString
                                var at = 0
                                while at < text.length {
                                    let line = text.lineRange(for: NSRange(location: at, length: 0))
                                    at = NSMaxRange(line)
                                    var content = line
                                    while content.length > 0, let last = UnicodeScalar(text.character(at: NSMaxRange(content) - 1)),
                                          CharacterSet.newlines.contains(last) || last.value == 0x2028 { content.length -= 1 }
                                    for number in sumNumbers(in: text, line: content, options: options) {
                                        numbers.append(number)
                                        tableSeen[TableSpot(table: location, row: r, column: c, range: number.range), default: []]
                                            .append(widget.location)
                                    }
                                }
                            }
                        }
                    }
                }
                results.values[widget.location] = Numbers.formatSum(numbers)
            case .wc:
                let count = widget.count.characters ? characterCount(s, range, options: widget.count) : wordCount(s, range)
                results.values[widget.location] = Numbers.grouped(count)
            case .math, .end, .hr, .paste, .numlist:
                break
            }
        }
        results.highlights = seen.map { Highlight(range: $0.key, sums: $0.value) }
            .sorted { $0.range.location < $1.range.location }
        results.tableHighlights = tableSeen
        results.answers.sort { $0.location < $1.location }
        // Two math areas can see the same line.
        var termsSeen = Set<Int>()
        results.terms = results.terms.sorted { $0.range.location < $1.range.location }
            .filter { termsSeen.insert($0.range.location).inserted }
        return results
    }

    /// The numbers a sum adds up in one line's text (`line`): all of them, or only the one
    /// that ends the line, leaving out any in backticks or quotation marks as `options` say.
    /// `endsWithNumber` says something after the text (a math answer) ends the line instead.
    static func sumNumbers(in s: NSString, line: NSRange, options: NoteWidget.SumOptions,
                           endsWithNumber: Bool = false) -> [Numbers.Found] {
        var found = Numbers.find(in: s, range: line)
        if options.endOfLine {
            if endsWithNumber { return [] }
            // Only a number with nothing after it but spaces or closing punctuation.
            guard let last = found.last else { return [] }
            let rest = s.substring(with: NSRange(location: NSMaxRange(last.range), length: NSMaxRange(line) - NSMaxRange(last.range)))
            guard rest.allSatisfy({ $0.isWhitespace || ".,;:!?)]}%\"”'’`".contains($0) }) else { return [] }
            found = [last]
        }
        var excluded: [NSRange] = []
        if options.ignoreCode { excluded += CodeParser.inlineSpans(s, in: line) }
        if options.ignoreQuotes { excluded += quotedSpans(s, in: line) }
        return found.filter { number in !excluded.contains { NSIntersectionRange($0, number.range).length > 0 } }
    }

    /// The stretches of `range` in double quotation marks, straight or curly, marks included.
    static func quotedSpans(_ s: NSString, in range: NSRange) -> [NSRange] {
        var spans: [NSRange] = []
        var open: Int?
        var curly = false
        for i in range.location..<NSMaxRange(range) {
            switch s.character(at: i) {
            case 0x22:  // "
                if let start = open, !curly {
                    spans.append(NSRange(location: start, length: i + 1 - start))
                    open = nil
                } else if open == nil {
                    open = i
                    curly = false
                }
            case 0x201C:  // “
                if open == nil { open = i; curly = true }
            case 0x201D:  // ”
                if let start = open, curly {
                    spans.append(NSRange(location: start, length: i + 1 - start))
                    open = nil
                }
            default: break
            }
        }
        return spans
    }

    /// The text a widget can see: whole paragraphs, from beside it to the end of the note or
    /// the nearest `:end` in its direction.
    static func sightline(of widget: Widget, ends: [Int], in s: NSString) -> NSRange {
        let own = s.paragraphRange(for: NSRange(location: widget.location, length: 0))
        switch widget.direction {
        case .down:
            let start = NSMaxRange(own)
            let stop = ends.first { $0 > widget.location }
                .map { s.paragraphRange(for: NSRange(location: $0, length: 0)).location } ?? s.length
            return NSRange(location: start, length: max(0, stop - start))
        case .up:
            let stop = own.location
            let start = ends.last { $0 < widget.location }
                .map { NSMaxRange(s.paragraphRange(for: NSRange(location: $0, length: 0))) } ?? 0
            return NSRange(location: start, length: max(0, stop - start))
        }
    }

    /// The characters in `range`, leaving out indentation, list markers, heading marks and
    /// line breaks, and spaces or widgets as `options` says. (Each widget, table, image or
    /// link is one character.)
    static func characterCount(_ s: NSString, _ range: NSRange, options: NoteWidget.CountOptions) -> Int {
        guard range.length > 0 else { return 0 }
        var count = 0
        var loc = range.location
        while loc < NSMaxRange(range) {
            let para = s.paragraphRange(for: NSRange(location: loc, length: 0))
            loc = NSMaxRange(para)
            let prefix = LineParser.parse(s, paragraphRange: para)
            var start = max(prefix.contentStart, range.location)
            if let marks = HeadingParser.marksRange(s, prefix) { start = max(start, NSMaxRange(marks)) }
            let end = min(prefix.contentEnd, NSMaxRange(range))
            guard end > start else { continue }
            for ch in s.substring(with: NSRange(location: start, length: end - start)) {
                if ch == "\u{FFFC}" {
                    if options.widgets { count += 1 }
                } else if ch.isNewline {
                    continue
                } else if ch.isWhitespace {
                    if options.whitespace { count += 1 }
                } else {
                    count += 1
                }
            }
        }
        return count
    }

    static func wordCount(_ s: NSString, _ range: NSRange) -> Int {
        guard range.length > 0 else { return 0 }
        // Widgets, chips and images aren't words.
        let text = s.substring(with: range).replacingOccurrences(of: "\u{FFFC}", with: " ")
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in
            count += 1
        }
        return count
    }
}

// MARK: - Numbers

enum Numbers {
    struct Found {
        var range: NSRange
        var value: Double
        var decimals: Int
    }

    /// A number standing on its own: not part of a word ("H2O", "v2") or another number. A
    /// minus sign counts when nothing is right before it ("-5", but "10-5" is 10 and 5).
    /// Thousands may be grouped with commas.
    static let pattern = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_.])(?:-(?=\.?\d))?(?:\d{1,3}(?:,\d{3})+(?!\d)|\d+)?(?:\.\d+)?(?<=\d)(?![\p{N}])"#)

    static func find(in s: NSString, range: NSRange) -> [Found] {
        guard range.length > 0 else { return [] }
        return pattern.matches(in: s as String, range: range).compactMap { match in
            let text = s.substring(with: match.range)
            guard let value = Double(text.replacingOccurrences(of: ",", with: "")) else { return nil }
            let decimals = text.firstIndex(of: ".").map { text.distance(from: $0, to: text.endIndex) - 1 } ?? 0
            return Found(range: match.range, value: value, decimals: decimals)
        }
    }

    static func formatSum(_ numbers: [Found]) -> String {
        let total = numbers.reduce(0) { $0 + $1.value }
        return format(total, decimals: min(6, numbers.map(\.decimals).max() ?? 0))
    }

    /// With exactly `decimals` places, or up to `maxDecimals` when `decimals` is nil.
    static func format(_ value: Double, decimals: Int? = nil, maxDecimals: Int = 10) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        formatter.decimalSeparator = "."
        formatter.minimumFractionDigits = decimals ?? 0
        formatter.maximumFractionDigits = decimals ?? maxDecimals
        formatter.roundingMode = .halfUp
        var text = formatter.string(from: NSNumber(value: value)) ?? String(value)
        // Rounding can leave "-0" or "-0.00".
        if text.hasPrefix("-"), text.dropFirst().allSatisfy({ $0 == "0" || $0 == "." || $0 == "," }) {
            text.removeFirst()
        }
        return text
    }

    static func grouped(_ n: Int) -> String { format(Double(n), decimals: 0) }

    /// From here up, or below `scientificBelow`, a math answer is shown in scientific notation.
    static let scientificFrom = 1e15
    static let scientificBelow = 1e-5

    /// A math answer: written out in full, or as `1.2346 × 10^20` when it's so big or so small
    /// that the full number would be a wall of zeros (or round to 0). Math can read either back.
    static func formatAnswer(_ value: Double) -> String {
        let magnitude = Swift.abs(value)
        guard magnitude >= scientificFrom || (magnitude > 0 && magnitude < scientificBelow) else { return format(value) }
        var exponent = Int(Foundation.floor(Foundation.log10(magnitude)))
        var mantissa = value / Foundation.pow(10, Double(exponent))
        // Rounding the mantissa can carry it to 10.
        if Swift.abs((mantissa * 10_000).rounded() / 10_000) >= 10 {
            mantissa /= 10
            exponent += 1
        }
        return format(mantissa, maxDecimals: 4) + " × 10^" + String(exponent)
    }

    /// `value` as a fraction n/d in lowest terms, when it is one (to within rounding error)
    /// with a denominator from 2 to `maxDenominator`. Whole numbers aren't fractions.
    static func fraction(_ value: Double, maxDenominator: Int = 10_000) -> (Int, Int)? {
        guard value.isFinite, Swift.abs(value) < 1e12, value != value.rounded() else { return nil }
        // Continued fraction convergents of |value|.
        let x = Swift.abs(value)
        var (h0, h1) = (0, 1), (k0, k1) = (1, 0)
        var rest = x
        for _ in 0..<40 {
            let a = Int(Foundation.floor(rest))
            let (h2, k2) = (a * h1 + h0, a * k1 + k0)
            guard k2 <= maxDenominator else { break }
            (h0, h1, k0, k1) = (h1, h2, k1, k2)
            if Swift.abs(Double(h1) / Double(k1) - x) <= 1e-9 * Swift.max(1, x) {
                return k1 > 1 ? (value < 0 ? -h1 : h1, k1) : nil
            }
            let frac = rest - Double(a)
            guard frac > 1e-12 else { break }
            rest = 1 / frac
        }
        return nil
    }
}

// MARK: - Math

enum MathArea {
    struct Result {
        var answers: [WidgetEngine.Answer] = []
        var variables: [WidgetEngine.Variable] = []
        var terms: [WidgetEngine.Term] = []
    }

    /// An empty slot in a math line, left by a chosen operation for a number to be typed in.
    static let placeholder = "\u{25A1}"
    static let placeholderCharacter: unichar = 0x25A1

    /// Walks the lines a math widget can see, top to bottom. `name = expression` sets a
    /// variable; a line ending in `=` gets its answer drawn after it (`name = expression =`
    /// does both). A line with an empty slot still waiting for a number gets no answer yet, nor
    /// does a name not set yet followed by `=` (a variable whose value is still to be typed).
    static func evaluate(_ s: NSString, range: NSRange, options: NoteWidget.MathOptions = .init()) -> Result {
        var result = Result()
        var variables: [String: Double] = [:]
        var loc = range.location
        while loc < NSMaxRange(range) {
            let para = s.paragraphRange(for: NSRange(location: loc, length: 0))
            guard para.length > 0 else { break }
            loc = NSMaxRange(para)
            let prefix = LineParser.parse(s, paragraphRange: para)
            guard !prefix.isContentEmpty else { continue }
            let placeholders = placeholderRanges(s, in: prefix.contentRange)
            result.terms += placeholders.map { WidgetEngine.Term(range: $0, isPlaceholder: true) }
            let content = HeadingParser.stripped(s.substring(with: prefix.contentRange))
            guard content.contains("=") else { continue }
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            let asks = trimmed.hasSuffix("=")
            var parts = trimmed.components(separatedBy: "=")
            if asks { parts.removeLast() }

            // What this line can use: the variables set before it.
            let known = variables
            var value: Double?
            switch parts.count {
            case 1:
                value = MathExpression.evaluate(parts[0], variables: variables)
                // A name not set yet, then `=`, is a variable being set, whose value is still to be
                // typed: no answer (and no `err`) until it is.
                if value == nil, MathExpression.variableName(parts[0]) != nil { continue }
            case 2 where MathExpression.variableName(parts[0]) == nil && parts[0].contains(","):
                // `a, b, c = 1, 2, 3` sets several at once (each value worked out with the
                // variables set before the line).
                let names = parts[0].components(separatedBy: ",").map(MathExpression.variableName)
                guard names.count > 1, names.allSatisfy({ $0 != nil }) else { continue }
                let pieces = MathExpression.splitValues(parts[1], count: names.count)
                let values = pieces?.map { MathExpression.evaluate($0, variables: known) } ?? []
                guard pieces != nil, values.allSatisfy({ $0 != nil }) else {
                    if asks, placeholders.isEmpty {
                        result.answers.append(WidgetEngine.Answer(location: prefix.contentEnd - 1, text: "err"))
                    }
                    continue
                }
                let spelledNames = parts[0].components(separatedBy: ",")
                for (index, name) in names.enumerated() {
                    guard let name, let value = values[index] else { continue }
                    variables[name] = value
                    let spelled = spelledNames[index].split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    let first = result.variables.first { $0.key == name }?.name ?? spelled
                    result.variables.append(WidgetEngine.Variable(name: first, value: value, line: para.location, area: range))
                }
                let raw = s.substring(with: prefix.contentRange) as NSString
                let firstEquals = raw.range(of: "=").location
                if firstEquals != NSNotFound {
                    let expression = NSRange(location: firstEquals + 1, length: raw.length - firstEquals - 1)
                    result.terms += MathExpression.termRanges(in: raw.substring(with: expression), variables: known).map {
                        WidgetEngine.Term(range: NSRange(location: prefix.contentStart + expression.location + $0.location,
                                                         length: $0.length), isPlaceholder: false)
                    }
                }
                if asks, placeholders.isEmpty {
                    let text = values.compactMap { $0 }.map { answer($0, options: options) }.joined(separator: ", ")
                    result.answers.append(WidgetEngine.Answer(location: prefix.contentEnd - 1, text: text))
                }
                continue
            case 2:
                let name = MathExpression.variableName(parts[0])
                value = MathExpression.evaluate(parts[1], variables: variables)
                if let name, let value {
                    variables[name] = value
                    let spelled = parts[0].split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    let first = result.variables.first { $0.key == name }?.name ?? spelled
                    result.variables.append(WidgetEngine.Variable(name: first, value: value, line: para.location, area: range))
                }
                if name == nil && asks { value = nil }
            default:
                guard asks else { continue }
            }
            // The numbers and variables in the expression (after a variable's name being set),
            // on lines math works out.
            if asks || value != nil {
                let raw = s.substring(with: prefix.contentRange) as NSString
                let firstEquals = raw.range(of: "=").location
                var expression = NSRange(location: 0, length: raw.length)
                if parts.count == 2, firstEquals != NSNotFound {
                    expression = NSRange(location: firstEquals + 1, length: raw.length - firstEquals - 1)
                }
                result.terms += MathExpression.termRanges(in: raw.substring(with: expression), variables: known).map {
                    WidgetEngine.Term(range: NSRange(location: prefix.contentStart + expression.location + $0.location,
                                                     length: $0.length), isPlaceholder: false)
                }
            }
            if asks, placeholders.isEmpty {
                let text = value.map { answer($0, options: options) } ?? "err"
                result.answers.append(WidgetEngine.Answer(location: prefix.contentEnd - 1, text: text, value: value,
                                                          line: prefix.contentRange))
            }
        }
        return result
    }

    /// Where the empty slots are in `range`.
    static func placeholderRanges(_ s: NSString, in range: NSRange) -> [NSRange] {
        var found: [NSRange] = []
        var search = range
        while search.length > 0 {
            let hit = s.range(of: placeholder, options: .literal, range: search)
            guard hit.location != NSNotFound else { break }
            found.append(hit)
            search = NSRange(location: NSMaxRange(hit), length: NSMaxRange(range) - NSMaxRange(hit))
        }
        return found
    }

    /// How an answer is shown: in full, in scientific notation when it's too big or too small
    /// for that to say anything, and with its fraction first when asked for and there is one.
    static func answer(_ value: Double, options: NoteWidget.MathOptions) -> String {
        let decimal = Numbers.formatAnswer(value)
        guard options.fractions, let (n, d) = Numbers.fraction(value) else { return decimal }
        return "\(n)/\(d) (\(decimal))"
    }
}

/// Arithmetic: + − × ÷ (or * and /), ^, %, ! (factorial), parentheses, variables, a few functions
/// (sqrt, abs, round, floor, ceil, ln, log, exp, sin, cos, tan) and pi.
enum MathExpression {
    enum Token: Equatable {
        case number(Double)
        case word(String)
        case op(Character)
        case open, close
    }

    static let functions: [String: (Double) -> Double] = [
        "sqrt": { $0.squareRoot() }, "abs": { Swift.abs($0) }, "round": { $0.rounded() }, "floor": { $0.rounded(.down) },
        "ceil": { $0.rounded(.up) }, "ln": { Foundation.log($0) }, "log": { Foundation.log10($0) }, "exp": { Foundation.exp($0) },
        "sin": { Foundation.sin($0) }, "cos": { Foundation.cos($0) }, "tan": { Foundation.tan($0) },
    ]

    static let constants: [String: Double] = ["pi": .pi, "π": .pi]

    /// n! for a whole number from 0 up (past 170! it's too big to hold, so nil).
    static func factorial(_ n: Double) -> Double? {
        guard n >= 0, n == n.rounded(), n <= 170 else { return nil }
        var product = 1.0
        var i = 2.0
        while i <= n { product *= i; i += 1 }
        return product
    }

    /// The values of `a, b, c = 1, 2, 3`: `text` cut at the commas outside parentheses into
    /// `count` pieces. Commas also group digits (`1,200`), so commas followed by a space are
    /// tried first, then every comma. Nil when neither gives `count` pieces.
    static func splitValues(_ text: String, count: Int) -> [String]? {
        func split(spaced: Bool) -> [String] {
            var pieces: [String] = []
            var current = ""
            var depth = 0
            let chars = Array(text)
            for (i, c) in chars.enumerated() {
                if c == "(" { depth += 1 } else if c == ")" { depth -= 1 }
                if c == ",", depth == 0, !spaced || (i + 1 < chars.count && chars[i + 1].isWhitespace) {
                    pieces.append(current)
                    current = ""
                } else {
                    current.append(c)
                }
            }
            pieces.append(current)
            return pieces
        }
        for spaced in [true, false] {
            let pieces = split(spaced: spaced)
            if pieces.count == count, pieces.allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { return pieces }
        }
        return nil
    }

    /// A variable's name in its canonical form (lowercased, single spaces), if `text` is one:
    /// words of letters, digits and underscores, starting with a letter.
    static func variableName(_ text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
        guard !words.isEmpty, let first = words.first?.first, first.isLetter || first == "_",
              words.allSatisfy({ $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } }) else { return nil }
        let name = words.joined(separator: " ")
        return functions[name] == nil ? name : nil
    }

    static func tokenize(_ text: String) -> [Token]? {
        scan(Array(text), lenient: false)?.map(\.token)
    }

    /// Where the numbers in `text` are, as math reads them (`1,200.5` is one number; the `2`
    /// in `x2` is part of a name). Anything math can't read is skipped.
    static func numberRanges(in text: String) -> [NSRange] {
        termRanges(in: text, variables: [:])
    }

    /// Where the numbers in `text` are, and the names of `variables` it uses, read as math
    /// reads them: the longest run of words that names a variable is one name.
    static func termRanges(in text: String, variables: [String: Double]) -> [NSRange] {
        let chars = Array(text)
        var offsets: [Int] = [0]  // the UTF-16 offset of each character
        for c in chars { offsets.append(offsets[offsets.count - 1] + c.utf16.count) }
        func nsRange(_ range: Range<Int>) -> NSRange {
            NSRange(location: offsets[range.lowerBound], length: offsets[range.upperBound] - offsets[range.lowerBound])
        }
        let tokens = scan(chars, lenient: true) ?? []
        var found: [NSRange] = []
        var i = 0
        while i < tokens.count {
            switch tokens[i].token {
            case .number:
                // A number after a word is part of a name (`x 1`).
                if i == 0 || { if case .word = tokens[i - 1].token { return false }; return true }() {
                    found.append(nsRange(tokens[i].range))
                }
                i += 1
            case .word:
                var words: [String] = []
                var j = i
                while j < tokens.count, case .word(let w) = tokens[j].token { words.append(w); j += 1 }
                let count = stride(from: words.count, through: 1, by: -1).first {
                    variables[words[0..<$0].joined(separator: " ")] != nil
                }
                if let count {
                    found.append(nsRange(tokens[i].range.lowerBound..<tokens[i + count - 1].range.upperBound))
                }
                i += count ?? 1
            default:
                i += 1
            }
        }
        return found
    }

    /// How tightly an expression holds together, loosest first: what an operator next to it
    /// needs it to be, at least, to be worked out as one piece.
    enum Binding: Int, Comparable {
        case sum = 1, product, negated, power, postfix, atom
        static func < (a: Binding, b: Binding) -> Bool { a.rawValue < b.rawValue }
    }

    /// How tightly `text` holds together: by the loosest operator outside its parentheses.
    /// Empty slots count as numbers.
    static func binding(of text: String) -> Binding {
        let tokens = scan(Array(text.replacingOccurrences(of: MathArea.placeholder, with: "1")), lenient: true)?.map(\.token) ?? []
        var loosest = Binding.atom
        var depth = 0
        for (i, token) in tokens.enumerated() {
            switch token {
            case .open: depth += 1
            case .close: depth -= 1
            case .op(let c) where depth == 0:
                let unary = (c == "-" || c == "+") && (i == 0 || isOperatorLike(tokens[i - 1]))
                let level: Binding = switch c {
                case _ where unary: .negated
                case "+", "-": .sum
                case "*", "/": .product
                case "^": .power
                default: .postfix
                }
                loosest = min(loosest, level)
            default: break
            }
        }
        return loosest
    }

    /// Whether `inserted`, put between `before` and `after` (the rest of the expression on
    /// either side), needs parentheses to be worked out as one piece: `□ + □` before `^ 2`
    /// does, and so does anything looser than a product after `−` or `÷`.
    static func needsParentheses(_ inserted: String, before: String, after: String) -> Bool {
        let left = scan(Array(before), lenient: true)?.map(\.token) ?? []
        let right = scan(Array(after), lenient: true)?.map(\.token) ?? []
        var needed = Binding.sum
        if case .op(let c)? = left.last {
            let unary = left.count == 1 || isOperatorLike(left[left.count - 2])
            let wants: Binding = switch c {
            case _ where (c == "-" || c == "+") && unary: .negated
            case "+": .sum
            case "-", "*": .product
            case "/", "^": .negated
            default: .sum  // after `%` or `!` nothing reads anyway
            }
            needed = max(needed, wants)
        }
        if case .op(let c)? = right.first {
            let wants: Binding = switch c {
            case "^": .postfix
            case "%", "!": .atom
            case "*", "/": .product
            default: .sum
            }
            needed = max(needed, wants)
        }
        return binding(of: inserted) < needed
    }

    /// Whether a `-` or `+` after `token` is a sign rather than a sum.
    private static func isOperatorLike(_ token: Token) -> Bool {
        switch token {
        case .op(let c): c != "%" && c != "!"
        case .open: true
        default: false
        }
    }

    /// The tokens in `chars`, each with the characters it came from. A lenient scan skips
    /// what it can't read rather than giving up.
    private static func scan(_ chars: [Character], lenient: Bool) -> [(token: Token, range: Range<Int>)]? {
        var tokens: [(token: Token, range: Range<Int>)] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace || "$€£¥".contains(c) { i += 1; continue }
            if c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                var j = i
                var digits = ""
                while j < chars.count {
                    let d = chars[j]
                    if d.isNumber || d == "." {
                        digits.append(d)
                        j += 1
                    } else if d == ",", !digits.isEmpty, !digits.contains("."), j + 3 < chars.count,
                              chars[(j + 1)...(j + 3)].allSatisfy(\.isNumber),
                              j + 4 >= chars.count || !chars[j + 4].isNumber {
                        j += 1  // a thousands separator
                    } else {
                        break
                    }
                }
                if let value = Double(digits) {
                    tokens.append((.number(value), i..<j))
                } else if !lenient {
                    return nil
                }
                i = j
                continue
            }
            if c.isLetter || c == "_" {
                var j = i
                while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "_" { j += 1 }
                tokens.append((.word(String(chars[i..<j]).lowercased()), i..<j))
                i = j
                continue
            }
            let token: Token
            switch c {
            case "+", "^", "%", "!": token = .op(c)
            case "-", "−", "–": token = .op("-")
            case "*", "×", "·": token = .op("*")
            case "/", "÷": token = .op("/")
            case "(": token = .open
            case ")": token = .close
            default:
                if !lenient { return nil }
                i += 1
                continue
            }
            tokens.append((token, i..<(i + 1)))
            i += 1
        }
        return tokens
    }

    static func evaluate(_ text: String, variables: [String: Double] = [:]) -> Double? {
        guard let tokens = tokenize(text), !tokens.isEmpty else { return nil }
        var parser = Parser(tokens: tokens, variables: variables)
        guard let value = parser.expression(), parser.index == tokens.count, value.isFinite else { return nil }
        return value
    }

    private struct Parser {
        let tokens: [Token]
        let variables: [String: Double]
        var index = 0

        var next: Token? { index < tokens.count ? tokens[index] : nil }

        mutating func expression() -> Double? {
            guard var value = term() else { return nil }
            while case .op(let c)? = next, c == "+" || c == "-" {
                index += 1
                guard let rhs = term() else { return nil }
                value = c == "+" ? value + rhs : value - rhs
            }
            return value
        }

        mutating func term() -> Double? {
            guard var value = unary() else { return nil }
            while case .op(let c)? = next, c == "*" || c == "/" {
                index += 1
                guard let rhs = unary() else { return nil }
                value = c == "*" ? value * rhs : value / rhs
            }
            return value
        }

        mutating func unary() -> Double? {
            if case .op(let c)? = next, c == "-" || c == "+" {
                index += 1
                guard let value = unary() else { return nil }
                return c == "-" ? -value : value
            }
            return power()
        }

        mutating func power() -> Double? {
            guard let base = postfix() else { return nil }
            if case .op("^")? = next {
                index += 1
                guard let exponent = unary() else { return nil }
                return Foundation.pow(base, exponent)
            }
            return base
        }

        mutating func postfix() -> Double? {
            guard var value = primary() else { return nil }
            while case .op(let c)? = next, c == "%" || c == "!" {
                index += 1
                if c == "%" {
                    value /= 100
                } else {
                    guard let product = MathExpression.factorial(value) else { return nil }
                    value = product
                }
            }
            return value
        }

        mutating func primary() -> Double? {
            switch next {
            case .number(let value)?:
                index += 1
                return value
            case .open?:
                index += 1
                guard let value = expression(), next == .close else { return nil }
                index += 1
                return value
            case .word?:
                return wordValue()
            default:
                return nil
            }
        }

        /// The longest run of words that names a variable, else a function call or a constant.
        mutating func wordValue() -> Double? {
            var words: [String] = []
            var j = index
            while j < tokens.count, case .word(let w) = tokens[j] { words.append(w); j += 1 }
            for count in stride(from: words.count, through: 1, by: -1) {
                if let value = variables[words[0..<count].joined(separator: " ")] {
                    index += count
                    return value
                }
            }
            let word = words[0]
            index += 1
            if let function = MathExpression.functions[word], next == .open {
                guard let argument = primary() else { return nil }
                return function(argument)
            }
            return MathExpression.constants[word]
        }
    }
}
