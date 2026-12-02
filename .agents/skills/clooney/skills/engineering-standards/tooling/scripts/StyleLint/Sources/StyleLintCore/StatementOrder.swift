import Foundation
import SwiftSyntax

private struct OrderedStatement {
    let node: CodeBlockItemSyntax
    let key: String
    let root: String
    let reads: Set<String>
    let isCall: Bool
    let multiline: Bool
}

private final class EffectProbe: SyntaxVisitor {
    var unsafe = false
    var reads: Set<String> = []
    init() { super.init(viewMode: .sourceAccurate) }
    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        unsafe = true
        return .skipChildren
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        unsafe = true
        return .skipChildren
    }

    override func visit(_ node: AwaitExprSyntax) -> SyntaxVisitorContinueKind {
        unsafe = true
        return .skipChildren
    }

    override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
        unsafe = true
        return .skipChildren
    }

    override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
        reads.insert(node.baseName.text)
        return .visitChildren
    }
}

extension RuleVisitor {
    private func keyPath(_ expression: ExprSyntax) -> String? {
        let text = expression.trimmedDescription
        return text.range(
            of: #"^[A-Za-z_$][\w$]*(?:\??\.[A-Za-z_][\w]*)*$"#,
            options: .regularExpression,
        ) == nil ? nil : text
    }

    private func constraintContext(_ node: Syntax) -> Bool {
        var parent = node.parent
        while let current = parent {
            if let closure = current.as(ClosureExprSyntax.self) {
                guard
                    let call = closure.parent?.as(FunctionCallExprSyntax.self),
                    let member = call.calledExpression.as(MemberAccessExprSyntax.self)
                else {
                    return false
                }

                return ["makeConstraints", "updateConstraints", "remakeConstraints"]
                    .contains(member.declName.baseName.text) &&
                    (member.base?.trimmedDescription.hasSuffix(".snp") ?? false)
            }
            parent = current.parent
        }
        return false
    }

    private func orderedStatement(
        _ item: CodeBlockItemSyntax,
        constraints: Bool,
    ) -> OrderedStatement? {
        guard let expression = item.item.as(ExprSyntax.self) else {
            return nil
        }

        let multiline = file.endLine(node: item) > file.line(node: item)
        if let sequence = expression.as(SequenceExprSyntax.self) {
            let elements = Array(sequence.elements)
            guard
                elements.count >= 3, elements[1].is(AssignmentExprSyntax.self),
                let key = keyPath(elements[0]), key.contains(".")
            else {
                return nil
            }

            // Initialization follows stored-property groups, not this rule.
            if key.hasPrefix("self.") {
                var parent = item.parent
                while let current = parent {
                    if current.is(InitializerDeclSyntax.self) {
                        return nil
                    }
                    if
                        current.is(FunctionDeclSyntax.self) || current
                            .is(ClosureExprSyntax.self)
                    {
                        break
                    }
                    parent = current.parent
                }
            }
            let effects = EffectProbe()
            for value in elements.dropFirst(2) {
                effects.walk(value)
            }
            guard !effects.unsafe else {
                return nil
            }

            return OrderedStatement(
                node: item,
                key: key,
                root: String(key.split(separator: ".")[0]),
                reads: effects.reads,
                isCall: false,
                multiline: multiline,
            )
        }
        guard
            var call = expression.as(FunctionCallExprSyntax.self),
            call.trailingClosure == nil, call.additionalTrailingClosures.isEmpty
        else {
            return nil
        }

        if constraints {
            while
                let member = call.calledExpression.as(MemberAccessExprSyntax.self),
                let inner = member.base?.as(FunctionCallExprSyntax.self)
            {
                call = inner
            }
        }
        guard
            let member = call.calledExpression.as(MemberAccessExprSyntax.self),
            let base = member.base, let receiver = keyPath(base)
        else {
            return nil
        }

        let method = member.declName.baseName.text
        let effects = EffectProbe()
        for argument in call.arguments {
            effects.walk(argument.expression)
        }
        guard !effects.unsafe else {
            return nil
        }

        let key: String
        if constraints {
            guard
                ["equalTo", "lessThanOrEqualTo", "greaterThanOrEqualTo", "equalToSuperview"]
                    .contains(method),
                receiver.contains(".")
            else {
                return nil
            }

            key = receiver.split(separator: ".").dropFirst().joined(separator: ".")
        } else {
            // Arbitrary calls can order effects. Limit this check to recognizable
            // configuration calls on distinct receivers; do not infer purity.
            guard method.hasPrefix("set") || method == "configure" else {
                return nil
            }

            key = receiver
        }
        return OrderedStatement(
            node: item,
            key: key,
            root: constraints ? key : String(receiver.split(separator: ".")[0]),
            reads: effects.reads,
            isCall: true,
            multiline: multiline,
        )
    }

    func checkStatementOrder(_ node: CodeBlockItemListSyntax) {
        let constraints = constraintContext(Syntax(node))
        var run: [OrderedStatement] = []
        func flush() {
            defer { run.removeAll() }
            guard run.count > 1 else {
                return
            }

            // A read of another receiver, overlapping writes, or two calls on
            // one receiver may impose order. Leave the entire run to review.
            for (index, first) in run.enumerated() {
                for second in run.dropFirst(index + 1) {
                    let a = first.key.replacingOccurrences(of: "?", with: "")
                    let b = second.key.replacingOccurrences(of: "?", with: "")
                    if
                        a == b || a.hasPrefix(b + ".") || b.hasPrefix(a + ".") ||
                        first.reads.contains(second.root) || second.reads.contains(first.root) ||
                        (!constraints && (first.isCall || second.isCall) && first.root == second
                            .root)
                    {
                        return
                    }
                }
            }
            let sorted = run.sorted {
                if $0.multiline != $1.multiline {
                    return !$0.multiline
                }
                return ($0.key.count, $0.key) < ($1.key.count, $1.key)
            }
            if run.map(\.key) != sorted.map(\.key) {
                report(
                    line: file.line(node: run[0].node),
                    rule: "statement-order",
                    message: "Order independent single-line configuration statements for this object by key-path length, then name. Keep effect-dependent order with a reasoned suppression.",
                )
            }
        }
        for item in node {
            guard
                let candidate = orderedStatement(item, constraints: constraints),
                !candidate.multiline
            else {
                flush()
                continue
            }

            if
                let previous = run.last,
                file.blankBetween(
                    first: file.endLine(node: previous.node),
                    second: file.line(node: item),
                ) ||
                item.leadingTrivia.contains(where: \.isComment) ||
                (!constraints && previous.root != candidate.root)
            {
                flush()
            }
            run.append(candidate)
        }
        flush()
    }
}
