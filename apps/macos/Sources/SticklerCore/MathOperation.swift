import Foundation

extension NSAttributedString.Key {
    /// Display-only: a number a math line works with (`false`), or an empty slot for one (`true`).
    public static let stMathTerm = NSAttributedString.Key("app.stickler.mathTerm")
}

/// Something math can do, offered in a list in math areas (type `@`, or ⌘.) and pasted in
/// with an empty slot (`□`) for each number it needs.
public struct MathOperation: Equatable {
    /// What's pasted in, with `□` for each number.
    public var template: String
    public var name: String
    /// What it can be found by, typed after the `@`.
    var keywords: [String]

    public static let all: [MathOperation] = [
        .init(template: "□ + □", name: "Add", keywords: ["add", "plus", "sum"]),
        .init(template: "□ − □", name: "Subtract", keywords: ["subtract", "minus", "difference", "less"]),
        .init(template: "□ × □", name: "Multiply", keywords: ["multiply", "times", "product"]),
        .init(template: "□ ÷ □", name: "Divide", keywords: ["divide", "over", "quotient"]),
        .init(template: "□^□", name: "Power", keywords: ["power", "exponent", "raise"]),
        .init(template: "□^2", name: "Square", keywords: ["square", "squared"]),
        .init(template: "sqrt(□)", name: "Square root", keywords: ["sqrt", "square root", "root"]),
        .init(template: "□% × □", name: "Percent of", keywords: ["percent", "percentage"]),
        .init(template: "□!", name: "Factorial", keywords: ["factorial"]),
        .init(template: "(□)", name: "Parentheses", keywords: ["parentheses", "brackets", "group"]),
        .init(template: "abs(□)", name: "Absolute value", keywords: ["abs", "absolute value"]),
        .init(template: "round(□)", name: "Round", keywords: ["round"]),
        .init(template: "floor(□)", name: "Round down", keywords: ["floor", "round down"]),
        .init(template: "ceil(□)", name: "Round up", keywords: ["ceil", "ceiling", "round up"]),
        .init(template: "ln(□)", name: "Natural log", keywords: ["ln", "natural log", "logarithm"]),
        .init(template: "log(□)", name: "Log base 10", keywords: ["log", "logarithm"]),
        .init(template: "exp(□)", name: "e to the power", keywords: ["exp", "exponential", "e"]),
        .init(template: "sin(□)", name: "Sine (radians)", keywords: ["sin", "sine"]),
        .init(template: "cos(□)", name: "Cosine (radians)", keywords: ["cos", "cosine"]),
        .init(template: "tan(□)", name: "Tangent (radians)", keywords: ["tan", "tangent"]),
        .init(template: "pi", name: "Pi", keywords: ["pi"]),
    ]

    /// The operations whose name or keywords start with `query` (any word of them).
    public static func matching(_ query: String) -> [MathOperation] {
        let query = query.lowercased()
        guard !query.isEmpty else { return all }
        return all.filter { op in
            ([op.name.lowercased()] + op.keywords).contains { phrase in
                phrase.hasPrefix(query) || phrase.split(separator: " ").contains { $0.hasPrefix(query) }
            }
        }
    }

    /// Whether the template's first slot can be filled by a number or name already typed
    /// before it (`□ + □` after `12 ` is just `+ □`).
    public var takesOperandBefore: Bool { template.hasPrefix(MathArea.placeholder) }
}

/// The math operations offered at the caret in a math area.
public struct OperationCompletion: Equatable {
    /// What a chosen operation replaces: the typed `@` and what follows it, or the selection.
    public var range: NSRange
    public var query: String
    public var matches: [MathOperation]
    public var selected: Int
    /// Opened with the keyboard shortcut rather than by typing `@`. The selected text, if
    /// any, goes in the operation's first slot.
    public var explicit = false

    public init(range: NSRange, query: String, matches: [MathOperation], selected: Int, explicit: Bool = false) {
        self.range = range
        self.query = query
        self.matches = matches
        self.selected = selected
        self.explicit = explicit
    }

    public var selectedOperation: MathOperation { matches[selected] }
}

