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

    /// `Module > Suite > test` from the description of a Swift Testing `Test.ID`
    /// (`Module.Suite/Nested/test(_:)/File.swift:3:4`).
    public static func swiftTesting(_ description: String) -> String {
        var components = description.split(separator: "/").map(String.init)
        if let last = components.last, last.range(of: ":[0-9]+:[0-9]+$", options: .regularExpression) != nil {
            components.removeLast()
        }
        guard let first = components.first else { return description }
        components = first.split(separator: ".", maxSplits: 1).map(String.init) + components.dropFirst()
        if let test = components.last, let parenthesis = test.firstIndex(of: "("), test.hasSuffix(")") {
            components[components.count - 1] = String(test[..<parenthesis])
        }
        return build(components)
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
