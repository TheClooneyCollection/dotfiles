// From the engineering-standards skill:
// https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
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
    for rule in [
        "stage-gaps",
        "default-in-switch",
        "shared-type-placement",
        "condition-layout",
        "multiline-statement-spacing",
        "statement-order",
        "step-paragraph-spacing",
        "trailing-closure-layout",
    ] {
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
            .contains { lines[$0 - 1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

struct TypeDeclaration {
    let names: [String]
    let hidden: Bool
    let line: Int
}

// Ignore newlines belonging only to data literals or closure bodies when
// deciding whether the surrounding statement needs visual separation.
private final class StatementLineElisions: SyntaxVisitor {
    var ranges: [Range<Int>] = []
    init() { super.init(viewMode: .sourceAccurate) }
    func omit(_ node: some SyntaxProtocol) {
        ranges
            .append(node.positionAfterSkippingLeadingTrivia.utf8Offset..<node
                .endPositionBeforeTrailingTrivia.utf8Offset)
    }

    override func visit(_ node: StringLiteralExprSyntax) -> SyntaxVisitorContinueKind {
        omit(node)
        return .skipChildren
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        omit(node)
        return .skipChildren
    }
}

final class RuleVisitor: SyntaxVisitor {
    let file: Source
    var findings: [Finding] = []
    var fixes: [ProposedFix] = []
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

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        var ancestor = node.parent
        while let current = ancestor {
            if current.is(LabeledExprSyntax.self) {
                return .visitChildren
            }
            if
                current.is(FunctionDeclSyntax.self) || current
                    .is(InitializerDeclSyntax.self) || current.is(AccessorDeclSyntax.self)
            {
                break
            }
            ancestor = current.parent
        }
        let closures = [node.trailingClosure].compactMap(\.self) + node.additionalTrailingClosures
            .map(\.closure)
        for closure in closures {
            guard
                let first = closure.statements.first,
                let last = closure.statements.last
            else {
                continue
            }

            if
                file.line(node: first) == file.line(node: closure.leftBrace) ||
                file.endLine(node: last) == file.line(node: closure.rightBrace)
            {
                proposeClosureFix(closure)
                report(
                    line: file.line(node: closure.leftBrace),
                    rule: "trailing-closure-layout",
                    message: "Put the trailing closure body and closing brace on separate lines.",
                )
            }
        }
        return .visitChildren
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

    func spacingCandidate(_ item: CodeBlockItemSyntax) -> Bool {
        func controlExpression(_ expression: ExprSyntax) -> Bool {
            expression.is(IfExprSyntax.self) || expression.is(SwitchExprSyntax.self)
        }
        if let variable = item.item.as(VariableDeclSyntax.self) {
            return variable.bindings.contains { $0.initializer != nil } &&
                variable.bindings.allSatisfy {
                    $0.accessorBlock == nil &&
                        !($0.initializer.map { controlExpression($0.value) } ?? false)
                }
        }
        if let expression = item.item.as(ExprSyntax.self) {
            return !controlExpression(expression)
        }
        if let statement = item.item.as(ExpressionStmtSyntax.self) {
            return !controlExpression(statement.expression)
        }
        if let statement = item.item.as(ReturnStmtSyntax.self) {
            return !(statement.expression.map { controlExpression($0) } ?? false)
        }
        return item.item.is(ThrowStmtSyntax.self)
    }

    func fencedBlock(_ item: CodeBlockItemSyntax) -> Bool {
        func control(_ expression: ExprSyntax) -> Bool {
            expression.is(IfExprSyntax.self) || expression.is(SwitchExprSyntax.self)
        }
        if let expression = item.item.as(ExprSyntax.self) {
            return control(expression)
        }
        if
            let statement = item.item
                .as(ExpressionStmtSyntax.self)
        {
            return control(statement.expression)
        }
        if let statement = item.item.as(ReturnStmtSyntax.self) {
            return statement.expression.map(control) ?? false
        }
        if let variable = item.item.as(VariableDeclSyntax.self) {
            return variable.bindings.contains { $0.initializer.map { control($0.value) } ?? false }
        }
        return item.item.is(GuardStmtSyntax.self) || item.item.is(ForStmtSyntax.self) ||
            item.item.is(WhileStmtSyntax.self) || item.item.is(RepeatStmtSyntax.self) ||
            item.item.is(DoStmtSyntax.self) || item.item.is(DeferStmtSyntax.self)
    }

    func multilineStatement(_ item: CodeBlockItemSyntax) -> Bool {
        guard file.endLine(node: item) > file.line(node: item) else {
            return false
        }

        if fencedBlock(item) {
            return true
        }
        guard spacingCandidate(item) else {
            return false
        }

        let elisions = StatementLineElisions()
        elisions.walk(item)
        let start = item.positionAfterSkippingLeadingTrivia.utf8Offset
        let bytes = Array(item.trimmedDescription.utf8)
        return bytes.enumerated().contains { index, byte in
            byte == 10 && !elisions.ranges.contains { $0.contains(start + index) }
        }
    }

    func commentLines(token: TokenSyntax, leading: Bool) -> [(start: Int, end: Int)] {
        var offset = leading ? token.position : token.endPositionBeforeTrailingTrivia
        let trivia = leading ? token.leadingTrivia : token.trailingTrivia
        var result: [(Int, Int)] = []
        for piece in trivia {
            let end = offset.advanced(by: piece.sourceLength.utf8Length)
            switch piece {
            case .lineComment,
                 .blockComment,
                 .docLineComment,
                 .docBlockComment:
                result.append((
                    file.converter.location(for: offset).line,
                    file.converter.location(for: end).line,
                ))

            default: break
            }
            offset = end
        }
        return result
    }

    func attachedStart(_ item: CodeBlockItemSyntax, after previousEnd: Int) -> Int {
        var start = file.line(node: item)
        guard let token = item.firstToken(viewMode: .sourceAccurate) else {
            return start
        }

        for comment in commentLines(token: token, leading: true).reversed() {
            if comment.start > previousEnd, !file.blankBetween(first: comment.end, second: start) {
                start = comment.start
            } else {
                break
            }
        }
        return start
    }

    func statementEnd(_ item: CodeBlockItemSyntax) -> Int {
        var end = file.endLine(node: item)
        if let token = item.lastToken(viewMode: .sourceAccurate) {
            for comment in commentLines(token: token, leading: false) where comment.start == end {
                end = comment.end
            }
        }
        return end
    }

    override func visit(_ node: CodeBlockItemListSyntax) -> SyntaxVisitorContinueKind {
        // Function/closure blocks, switch case bodies and #if branches each own
        // a statement list; their first and last items need no boundary gap.
        checkStatementOrder(node)
        checkStepParagraphs(node)
        let statements = Array(node)
        for (index, statement) in statements.enumerated() where multilineStatement(statement) {
            var missing: [String] = []
            var edits: [TextEdit] = []
            if index > 0 {
                let previousEnd = statementEnd(statements[index - 1])
                if
                    !file.blankBetween(
                        first: previousEnd,
                        second: attachedStart(statement, after: previousEnd),
                    )
                {
                    missing.append("before")
                    if
                        let edit = gapEdit(
                            after: previousEnd,
                            before: attachedStart(statement, after: previousEnd),
                        )
                    {
                        edits.append(edit)
                    }
                }
            }
            if index + 1 < statements.count {
                let end = statementEnd(statement)
                if
                    !file.blankBetween(
                        first: end,
                        second: attachedStart(statements[index + 1], after: end),
                    )
                {
                    missing.append("after")
                    if
                        let edit = gapEdit(
                            after: end,
                            before: attachedStart(statements[index + 1], after: end),
                        )
                    {
                        edits.append(edit)
                    }
                }
            }
            if !edits.isEmpty {
                fixes.append(ProposedFix(
                    line: file.line(node: statement),
                    rule: "multiline-statement-spacing",
                    edits: edits,
                ))
            }
            if !missing.isEmpty {
                report(
                    line: file.line(node: statement),
                    rule: "multiline-statement-spacing",
                    message: "Add a blank line " + missing
                        .joined(separator: " and ") +
                        " this multiline statement; keep leading comments attached.",
                )
            }
        }
        return .visitChildren
    }

    func checkStepParagraphs(_ node: CodeBlockItemListSyntax) {
        var parent = node.parent
        while let current = parent {
            if
                current.is(CodeBlockSyntax.self) || current.is(ClosureExprSyntax.self) || current
                    .is(AccessorBlockSyntax.self)
            {
                break
            }
            if current.is(SourceFileSyntax.self) {
                return
            }
            parent = current.parent
        }
        let statements = Array(node)
        for (first, next) in zip(statements, statements.dropFirst()) {
            let declaration = first.item.is(VariableDeclSyntax.self) && !next.item
                .is(DeclSyntax.self)
            var expression = first.item.as(ExprSyntax.self)
            while let current = expression {
                if let wrapped = current.as(TryExprSyntax.self) {
                    expression = wrapped.expression
                } else if
                    let wrapped = current
                        .as(AwaitExprSyntax.self)
                {
                    expression = wrapped.expression
                } else {
                    break
                }
            }
            let call = expression?.as(FunctionCallExprSyntax.self)
            let member = call?.calledExpression.as(MemberAccessExprSyntax.self)
            let superCall = member?.base?.is(SuperExprSyntax.self) == true
            guard declaration || superCall else {
                continue
            }

            let end = statementEnd(first)
            if !file.blankBetween(first: end, second: attachedStart(next, after: end)) {
                if let edit = gapEdit(after: end, before: attachedStart(next, after: end)) {
                    fixes.append(ProposedFix(
                        line: file.line(node: first),
                        rule: "step-paragraph-spacing",
                        edits: [edit],
                    ))
                }
                report(
                    line: file.line(node: first),
                    rule: "step-paragraph-spacing",
                    message: "Separate a super call or local declaration from the following execution step with a blank line.",
                )
            }
        }
    }

    func checkConditions(
        keyword: TokenSyntax,
        conditions: ConditionElementListSyntax,
        body: CodeBlockSyntax,
        elseKeyword: TokenSyntax? = nil,
    ) {
        guard conditions.count > 1 else {
            return
        }

        let keywordLine = file.line(node: keyword)
        let line = file.lines[keywordLine - 1]
        let baseIndent = String(line.prefix { $0 == " " || $0 == "\t" })
        func prefix(token: TokenSyntax) -> String {
            let location = file.converter.location(for: token.positionAfterSkippingLeadingTrivia)
            return String(
                decoding: file.lines[location.line - 1].utf8.prefix(location.column - 1),
                as: UTF8.self,
            )
        }
        let keywordPrefix = prefix(token: keyword)
            .trimmingCharacters(in: .whitespaces)
        // A chained branch may keep `} else if` together; conditions start below it.
        let chain = keyword.text == "if" && ["else", "} else"].contains(keywordPrefix)
        var valid = keywordPrefix.isEmpty || chain || keywordPrefix == "return"
        var previousLine = keywordLine
        var conditionIndent: String?
        for condition in conditions {
            guard let first = condition.firstToken(viewMode: .sourceAccurate) else {
                continue
            }

            let startLine = file.line(node: first)
            let indent = prefix(token: first)
            valid = valid && startLine > previousLine &&
                indent.allSatisfy { $0 == " " || $0 == "\t" } &&
                indent.hasPrefix(baseIndent) && indent.count > baseIndent.count
            if let conditionIndent {
                valid = valid && indent == conditionIndent
            } else {
                conditionIndent = indent
            }
            if let comma = condition.trailingComma {
                valid = valid && file.line(node: comma) == file.endLine(node: condition.condition)
            }
            previousLine = file.endLine(node: condition)
        }
        let opening = elseKeyword ?? body.leftBrace
        valid = valid && file.line(node: opening) > previousLine &&
            prefix(token: opening) == baseIndent &&
            file.line(node: opening) == file.line(node: body.leftBrace)
        if let next = body.leftBrace.nextToken(viewMode: .sourceAccurate) {
            valid = valid && file.line(node: next) > file.line(node: body.leftBrace)
        }
        if !valid {
            report(
                line: keywordLine,
                rule: "condition-layout",
                message: "Put the keyword, each indented condition, and the aligned body opening on separate lines.",
            )
        }
    }

    override func visit(_ node: GuardStmtSyntax) -> SyntaxVisitorContinueKind {
        checkConditions(
            keyword: node.guardKeyword,
            conditions: node.conditions,
            body: node.body,
            elseKeyword: node.elseKeyword,
        )
        return .visitChildren
    }

    override func visit(_ node: IfExprSyntax) -> SyntaxVisitorContinueKind {
        checkConditions(keyword: node.ifKeyword, conditions: node.conditions, body: node.body)
        return .visitChildren
    }

    override func visit(_ node: WhileStmtSyntax) -> SyntaxVisitorContinueKind {
        checkConditions(keyword: node.whileKeyword, conditions: node.conditions, body: node.body)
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
