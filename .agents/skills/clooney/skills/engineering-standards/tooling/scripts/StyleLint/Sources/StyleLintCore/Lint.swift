// From the engineering-standards skill: https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
// Change it there first, then copy it into projects.

import Foundation
import SwiftParser
import SwiftSyntax

public func lint(
    sources: [String: String],
    external: ExternalFindings = .init(),
    options: Options = .init(),
) -> [Finding] {
    let files = sources.map { Source(path: $0.key, text: $0.value) }
    var rules = external.rules
    rules["single-use-internal"] = rules["single-use-internal"] ?? .advisory
    for rule in ["stage-gaps", "default-in-switch", "shared-type-placement"] {
        rules[rule] = .error
    }
    var findings = external.findings.map { finding in
        var finding = finding
        finding.severity = integrityRules
            .contains(finding.rule) ? .error : rules[finding.rule] ?? .error
        return finding
    }
    for file in files {
        let visitor = RuleVisitor(file: file)
        visitor.walk(file.tree)
        findings += visitor.findings
        if !options.isTest(path: file.path) {
            for type in visitor.types where !type.hidden {
                let stem = URL(fileURLWithPath: file.path).deletingPathExtension().lastPathComponent
                let owner = type.names[0]
                if
                    stem.components(separatedBy: "+")[0] == owner || stem.replacingOccurrences(
                        of: "+",
                        with: ".",
                    ) == type.names.joined(separator: ".")
                {
                    continue
                }
                let count = files.count(where: { other in
                    other.path != file.path && !options.isTest(path: other.path) && other
                        .identifiers
                        .contains(type.names.last!) &&
                        (type.names.count == 1 || other.identifiers.contains(owner))
                })
                if count >= 2 {
                    findings.append(Finding(
                        path: file.path,
                        line: type.line,
                        rule: "shared-type-placement",
                        message: "Review placement of \(type.names.joined(separator: ".")), used in \(count) other files.",
                    ))
                }
            }
        }
    }
    var result = findings.filter { sources[$0.path] == nil }
    for file in files {
        result += suppress(
            file: file,
            findings: findings.filter { $0.path == file.path },
            rules: rules,
        )
    }
    return Set(result).sorted {
        ($0.path, $0.line, $0.rule, $0.message) < ($1.path, $1.line, $1.rule, $1.message)
    }
}

struct Source {
    let path: String
    let text: String
    let tree: SourceFileSyntax
    let converter: SourceLocationConverter
    let lines: [String]
    let identifiers: Set<String>

    init(path: String, text: String) {
        self.path = path
        self.text = text
        tree = Parser.parse(source: text)
        converter = SourceLocationConverter(fileName: path, tree: tree)
        lines = text.components(separatedBy: "\n")
        identifiers = Set(tree.tokens(viewMode: .sourceAccurate).compactMap {
            if case let .identifier(name) = $0.tokenKind {
                return name
            }
            return nil
        })
    }

    func line(node: some SyntaxProtocol) -> Int { converter
        .location(for: node.positionAfterSkippingLeadingTrivia).line
    }

    func endLine(node: some SyntaxProtocol) -> Int { converter
        .location(for: node.endPositionBeforeTrailingTrivia).line
    }

    func blankBetween(first: Int, second: Int) -> Bool {
        guard second > first + 1 else {
            return false
        }

        return ((first + 1)..<second)
            .contains { lines[$0 - 1].trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

struct TypeDeclaration {
    let names: [String]
    let hidden: Bool
    let line: Int
}

final class RuleVisitor: SyntaxVisitor {
    let file: Source
    var findings: [Finding] = []
    var types: [TypeDeclaration] = []
    init(file: Source) { self.file = file; super.init(viewMode: .sourceAccurate) }

    func report(line: Int, rule: String, message: String) {
        findings.append(Finding(path: file.path, line: line, rule: rule, message: message))
    }

    func checkBody(body: CodeBlockSyntax?, declaration: some SyntaxProtocol) {
        guard let body, body.statements.count >= 2 else {
            return
        }

        let statements = Array(body.statements)
        let gaps = zip(statements, statements.dropFirst()).contains { file.blankBetween(
            first: file.endLine(node: $0),
            second: file.line(node: $1),
        ) }
        if file.endLine(node: body) - file.line(node: body) + 1 > 8, !gaps {
            report(
                line: file.line(node: declaration),
                rule: "stage-gaps",
                message: "Review stages in this long function with no blank lines.",
            )
        }
        if statements.count >= 3, let last = statements.last, last.item.is(ReturnStmtSyntax.self) {
            let line = file.line(node: last)
            if
                line > 1, !file.lines[line - 2].trimmingCharacters(in: .whitespaces).isEmpty,
                !file.lines[line - 2].contains("// stylelint:")
            {
                report(
                    line: line,
                    rule: "stage-gaps",
                    message: "Separate the guard or final return stage.",
                )
            }
        }
    }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind { checkBody(
        body: node.body,
        declaration: node,
    ); return .visitChildren }
    override func visit(_ node: InitializerDeclSyntax) -> SyntaxVisitorContinueKind { checkBody(
        body: node.body,
        declaration: node,
    ); return .visitChildren }
    override func visit(_ node: CodeBlockSyntax) -> SyntaxVisitorContinueKind {
        // Guards are checked only within func/init bodies, excluding closures and accessors.
        var parent = node.parent
        while let current = parent {
            if
                current.is(ClosureExprSyntax.self) || current
                    .is(AccessorDeclSyntax.self)
            {
                return .visitChildren
            }
            if
                current.is(FunctionDeclSyntax.self) || current
                    .is(InitializerDeclSyntax.self)
            {
                break
            }
            parent = current.parent
        }
        if parent != nil {
            let statements = Array(node.statements)
            for (first, next) in zip(statements, statements.dropFirst())
                where first.item.is(GuardStmtSyntax.self) && !next.item.is(GuardStmtSyntax.self)
            {
                if
                    !file.blankBetween(
                        first: file.endLine(node: first),
                        second: file.line(node: next),
                    )
                {
                    report(
                        line: file.line(node: next),
                        rule: "stage-gaps",
                        message: "Separate the guard or final return stage.",
                    )
                }
            }
        }
        return .visitChildren
    }

    override func visit(_ node: SwitchExprSyntax) -> SyntaxVisitorContinueKind {
        let cases = node.cases.compactMap { $0.as(SwitchCaseSyntax.self) }
        let labels = cases.compactMap { $0.label.as(SwitchCaseLabelSyntax.self) }
        guard
            !labels.isEmpty,
            labels.allSatisfy({ $0.caseItems.allSatisfy { enumPattern(pattern: $0.pattern) } })
        else {
            return .visitChildren
        }

        for item in cases
            where item.label.is(SwitchDefaultLabelSyntax.self) && item.attribute == nil
        {
            report(
                line: file.line(node: item.label),
                rule: "default-in-switch",
                message: "List enum cases explicitly instead of using default.",
            )
        }
        return .visitChildren
    }

    func enumPattern(pattern: PatternSyntax, binding: Bool = false) -> Bool {
        if let binding = pattern.as(ValueBindingPatternSyntax.self) {
            return enumPattern(pattern: binding.pattern, binding: true)
        }
        guard let expression = pattern.as(ExpressionPatternSyntax.self)?.expression
        else {
            return false
        }

        if
            let member = expression
                .as(MemberAccessExprSyntax.self)
        {
            return enumMember(member: member)
        }
        if
            let call = expression.as(FunctionCallExprSyntax.self),
            let member = call.calledExpression
                .as(MemberAccessExprSyntax.self)
        {
            return enumMember(member: member) && call.arguments.allSatisfy {
                catchAllArgument(expression: $0.expression, binding: binding)
            }
        }
        return false
    }

    func catchAllArgument(expression: ExprSyntax, binding: Bool) -> Bool {
        if expression.is(DiscardAssignmentExprSyntax.self) {
            return true
        }
        if expression.is(DeclReferenceExprSyntax.self) {
            return binding
        }
        if let pattern = expression.as(PatternExprSyntax.self)?.pattern {
            if let value = pattern.as(ValueBindingPatternSyntax.self) {
                return value.pattern.is(IdentifierPatternSyntax.self) ||
                    value.pattern.is(WildcardPatternSyntax.self)
            }
            return pattern.is(WildcardPatternSyntax.self) ||
                (binding && pattern.is(IdentifierPatternSyntax.self))
        }
        return false
    }

    func enumMember(member: MemberAccessExprSyntax) -> Bool {
        guard let base = member.base else {
            return true
        }

        if base.is(DeclReferenceExprSyntax.self) {
            return true
        }
        if let parent = base.as(MemberAccessExprSyntax.self) {
            return enumMember(member: parent)
        }
        return false
    }

    func record(node: some SyntaxProtocol, name: String, modifiers: DeclModifierListSyntax) {
        var names = [name]
        var hidden = modifiers.contains { ["private", "fileprivate"].contains($0.name.text) }
        var parent = node.parent
        while let current = parent {
            if let type = current.as(StructDeclSyntax.self) {
                names.insert(
                    type.name.text,
                    at: 0,
                ); hidden = hidden || isPrivate(modifiers: type.modifiers)
            }
            if let type = current.as(EnumDeclSyntax.self) {
                names.insert(
                    type.name.text,
                    at: 0,
                ); hidden = hidden || isPrivate(modifiers: type.modifiers)
            }
            if let type = current.as(ClassDeclSyntax.self) {
                names.insert(
                    type.name.text,
                    at: 0,
                ); hidden = hidden || isPrivate(modifiers: type.modifiers)
            }
            if let type = current.as(ActorDeclSyntax.self) {
                names.insert(
                    type.name.text,
                    at: 0,
                ); hidden = hidden || isPrivate(modifiers: type.modifiers)
            }
            if let ext = current.as(ExtensionDeclSyntax.self) {
                names.insert(
                    contentsOf: ext.extendedType.trimmedDescription.split(separator: ".")
                        .map(String.init),
                    at: 0,
                )
                hidden = hidden || isPrivate(modifiers: ext.modifiers)
            }
            parent = current.parent
        }
        types.append(TypeDeclaration(names: names, hidden: hidden, line: file.line(node: node)))
    }

    func isPrivate(modifiers: DeclModifierListSyntax) -> Bool { modifiers.contains { [
        "private",
        "fileprivate",
    ].contains($0.name.text) } }
    override func visit(_ node: StructDeclSyntax) -> SyntaxVisitorContinueKind { record(
        node: node,
        name: node.name.text,
        modifiers: node.modifiers,
    ); return .visitChildren }
    override func visit(_ node: EnumDeclSyntax) -> SyntaxVisitorContinueKind { record(
        node: node,
        name: node.name.text,
        modifiers: node.modifiers,
    ); return .visitChildren }
    override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind { record(
        node: node,
        name: node.name.text,
        modifiers: node.modifiers,
    ); return .visitChildren }
    override func visit(_ node: ActorDeclSyntax) -> SyntaxVisitorContinueKind { record(
        node: node,
        name: node.name.text,
        modifiers: node.modifiers,
    ); return .visitChildren }
}
