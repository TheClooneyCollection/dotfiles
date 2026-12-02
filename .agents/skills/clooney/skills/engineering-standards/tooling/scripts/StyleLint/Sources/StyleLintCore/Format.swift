import Foundation
import SwiftParser
import SwiftSyntax

struct TextEdit: Hashable {
    let start: Int
    let end: Int
    let text: String
}

struct ProposedFix {
    let line: Int
    let rule: String
    let edits: [TextEdit]
}

/// Syntax fixes share lint recognition and suppression handling. Malformed input
/// and edits that would introduce parser errors are left unchanged.
public func format(
    source: String,
    path: String = "Example.swift",
    rules: Set<String>? = nil,
) -> String {
    // Source line helpers use LF/CRLF. Refuse lone CR rather than misplace edits.
    let originalBytes = Array(source.utf8)
    guard
        !originalBytes.indices.contains(where: {
            originalBytes[$0] == 13 &&
                ($0 + 1 == originalBytes.count || originalBytes[$0 + 1] != 10)
        })
    else {
        return source
    }
    var result = source
    let selected = rules ?? [
        "step-paragraph-spacing",
        "multiline-statement-spacing",
        "trailing-closure-layout",
    ]
    while true {
        let file = Source(path: path, text: result)
        guard !file.tree.hasError else {
            return result
        }

        let visitor = RuleVisitor(file: file)
        visitor.walk(file.tree)
        let findings = lint(sources: [path: result])
        let fixes = visitor.fixes.filter { fix in
            selected.contains(fix.rule) && findings
                .contains { $0.line == fix.line && $0.rule == fix.rule }
        }
        // Gap insertions cannot overlap or change token attachment: batch them.
        // Reparse around other edits so nested offsets and suppressions stay current.
        guard let fix = fixes.first else {
            return result
        }

        let gapRules: Set<String> = ["step-paragraph-spacing", "multiline-statement-spacing"]
        let edits = gapRules.contains(fix.rule) ? fixes.filter { gapRules.contains($0.rule) }
            .flatMap(\.edits) : fix.edits
        var bytes = Array(result.utf8)
        for edit in Set(edits).sorted(by: { $0.start > $1.start }) {
            bytes.replaceSubrange(edit.start..<edit.end, with: edit.text.utf8)
        }
        let next = String(decoding: bytes, as: UTF8.self)
        guard next != result, !Parser.parse(source: next).hasError else {
            return result
        }

        result = next
    }
}

extension RuleVisitor {
    func gapEdit(after end: Int, before start: Int) -> TextEdit? {
        guard start > end, !file.blankBetween(first: end, second: start) else {
            return nil
        }

        let bytes = Array(file.text.utf8)
        var offset = 0
        var line = 1
        while line < start, offset < bytes.count {
            if bytes[offset] == 10 {
                line += 1
            }
            offset += 1
        }
        return TextEdit(
            start: offset,
            end: offset,
            text: file.text.contains("\r\n") ? "\r\n" : "\n",
        )
    }
}

extension RuleVisitor {
    func proposeClosureFix(_ closure: ClosureExprSyntax) {
        guard
            let first = closure.statements.first,
            let last = closure.statements.last
        else {
            return
        }

        // Moving comment trivia can change attachment or a suppression target.
        guard
            !closure.tokens(viewMode: .sourceAccurate).contains(where: {
                $0.leadingTrivia.contains(where: \.isComment) || $0.trailingTrivia
                    .contains(where: \.isComment)
            })
        else {
            return
        }

        let newline = file.text.contains("\r\n") ? "\r\n" : "\n"
        let indent = String(file.lines[file.line(node: closure.leftBrace) - 1]
            .prefix { $0 == " " || $0 == "\t" })
        let unit = indent.contains("\t") ? "\t" : "    "
        var edits: [TextEdit] = []
        if file.line(node: first) == file.line(node: closure.leftBrace) {
            let start = closure.signature?.endPositionBeforeTrailingTrivia ?? closure.leftBrace
                .endPositionBeforeTrailingTrivia
            edits.append(TextEdit(
                start: start.utf8Offset,
                end: first.positionAfterSkippingLeadingTrivia.utf8Offset,
                text: newline + indent + unit,
            ))
        }
        if file.endLine(node: last) == file.line(node: closure.rightBrace) {
            edits.append(TextEdit(
                start: last.endPositionBeforeTrailingTrivia.utf8Offset,
                end: closure.rightBrace.positionAfterSkippingLeadingTrivia.utf8Offset,
                text: newline + indent,
            ))
        }
        if !edits.isEmpty {
            fixes.append(ProposedFix(
                line: file.line(node: closure.leftBrace),
                rule: "trailing-closure-layout",
                edits: edits,
            ))
        }
    }
}
