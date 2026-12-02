// From the engineering-standards skill:
// https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
// Change it there first, then copy it into projects.

import Foundation
import SwiftSyntax

private struct Span {
    let start: Int
    let end: Int
    let rule: String
    let directive: Int
}

let integrityRules: Set<String> = [
    "invalid-suppression",
    "unknown-rule",
    "disable-without-reason",
    "unused-suppression",
]

func suppress(file: Source, findings: [Finding], rules: [String: Severity]) -> [Finding] {
    var comments: [(Int, String)] = []
    for token in file.tree.tokens(viewMode: .sourceAccurate) {
        for (trivia, position) in [
            (token.leadingTrivia, token.position),
            (token.trailingTrivia, token.endPositionBeforeTrailingTrivia),
        ] {
            var offset = position
            for piece in trivia {
                if case let .lineComment(text) = piece {
                    comments.append((
                        file.converter.location(for: offset).line,
                        String(text.dropFirst(2)).trimmingCharacters(in: .whitespaces),
                    ))
                }
                offset = offset.advanced(by: piece.sourceLength.utf8Length)
            }
        }
    }
    let codeLines = Set(file.tree.tokens(viewMode: .sourceAccurate).filter { token in
        var parent = token.parent
        while let node = parent {
            if node.is(AttributeSyntax.self) {
                return false
            }
            parent = node.parent
        }
        return token.tokenKind != .endOfFile
    }.map { file.line(node: $0) })
    var diagnostics: [Finding] = []
    var spans: [Span] = []
    var active: [String: Int] = [:]
    func error(line: Int, rule: String, message: String) {
        diagnostics.append(Finding(path: file.path, line: line, rule: rule, message: message))
    }
    for (line, text) in comments.sorted(by: { $0.0 < $1.0 }) where text.hasPrefix("stylelint:") {
        let parts = text.split(maxSplits: 1, whereSeparator: { $0.isWhitespace }).map(String.init)
        let command = String(parts[0].dropFirst("stylelint:".count))
        guard
            parts.count == 2,
            ["disable", "disable:next", "disable:this", "enable"].contains(command)
        else {
            error(
                line: line,
                rule: "invalid-suppression",
                message: "Use disable[:next|:this] or enable followed by a rule.",
            )
            continue
        }

        let payload = parts[1]
        let separator = payload.range(of: " - ")
        let ruleText = separator.map { String(payload[..<$0.lowerBound]) } ?? payload
            .components(separatedBy: " -")[0]
        let names = Set(ruleText.split(whereSeparator: { $0.isWhitespace || $0 == "," })
            .map(String.init))
        guard !names.isEmpty else {
            error(
                line: line,
                rule: "invalid-suppression",
                message: "Specify at least one stylelint rule.",
            )
            continue
        }

        let unknown = names.filter { rules[$0] == nil || integrityRules.contains($0) }
        for name in unknown.sorted() {
            error(
                line: line,
                rule: "unknown-rule",
                message: "Unknown stylelint rule: \(name).",
            )
        }
        let missingReason = command != "enable" &&
            (separator == nil || String(payload[separator!.upperBound...])
                .trimmingCharacters(in: .whitespaces).isEmpty)
        if missingReason {
            error(
                line: line,
                rule: "disable-without-reason",
                message: "Add \" - reason\" to the disable directive.",
            )
        }
        if !unknown.isEmpty || missingReason {
            continue
        }
        for name in names.sorted() {
            switch command {
            case "enable":
                if let start = active.removeValue(forKey: name) {
                    spans.append(Span(
                        start: start,
                        end: line,
                        rule: name,
                        directive: start,
                    ))
                } else {
                    error(
                        line: line,
                        rule: "invalid-suppression",
                        message: "No matching disable for \(name).",
                    )
                }

            case "disable:next":
                var target = line + 1
                // Skip attribute-only, comment-only and empty lines up to the next code.
                while target <= file.lines.count, !codeLines.contains(target) {
                    target += 1
                }
                spans.append(Span(start: line + 1, end: target, rule: name, directive: line))

            case "disable:this": spans.append(Span(
                    start: line,
                    end: line,
                    rule: name,
                    directive: line,
                ))

            default:
                if active[name] != nil {
                    error(
                        line: line,
                        rule: "invalid-suppression",
                        message: "\(name) is already disabled; enable it before disabling again.",
                    )
                } else {
                    active[name] = line
                }
            }
        }
    }
    for (name, line) in active {
        error(
            line: line,
            rule: "invalid-suppression",
            message: "Missing matching enable for \(name).",
        )
    }
    var used = Set<Int>()
    let remaining = findings.filter { finding in
        if integrityRules.contains(finding.rule) {
            return true
        }
        let matches = spans.indices
            .filter {
                spans[$0].rule == finding.rule && spans[$0].start <= finding.line && finding
                    .line <= spans[$0].end
            }
        if
            let owner = matches
                .min(by: { (spans[$0].end - spans[$0].start, -spans[$0].directive) < (
                    spans[$1].end - spans[$1].start,
                    -spans[$1].directive,
                ) })
        {
            used.insert(owner)
            return false
        }
        return true
    }
    for index in spans.indices
        where !used.contains(index) && rules[spans[index].rule] != .advisory
    {
        let span = spans[index]
        error(
            line: span.directive,
            rule: "unused-suppression",
            message: "Disable for \(span.rule) suppresses no finding; remove it.",
        )
    }
    return remaining + diagnostics
}
