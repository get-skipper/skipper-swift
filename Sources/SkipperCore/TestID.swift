import Foundation

public enum TestID {
    /// Canonical form used for every lookup: trim, lowercase, collapse whitespace.
    public static func normalize(_ id: String) -> String {
        id.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    /// `Module > Suite > test`.
    public static func build(_ parts: [String]) -> String {
        parts.joined(separator: " > ")
    }

    /// Splits a reflected type name (`Module.Outer.Inner`) into ID parts, dropping
    /// the `(unknown context at $…)` of private types and generic arguments.
    public static func typeParts(_ reflected: String) -> [String] {
        var name = ""
        var depth = 0
        for character in reflected {
            if character == "(" || character == "<" {
                depth += 1
            } else if character == ")" || character == ">" {
                depth -= 1
            } else if depth == 0 {
                name.append(character)
            }
        }
        return name.split(separator: ".").map(String.init)
    }
}
