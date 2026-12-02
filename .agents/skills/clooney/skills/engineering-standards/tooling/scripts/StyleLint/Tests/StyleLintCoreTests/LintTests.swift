// From the engineering-standards skill:
// https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
// Change it there first, then copy it into projects.

import Foundation
import StyleLintCore
import Testing

private func check(source: String, rule: String) -> [Finding] {
    lint(sources: ["Example.swift": source]).filter { $0.rule == rule }
}

@Test func stageReviewIncludesAttributesAndSkipsSingleStatements() {
    let many = (1...9).map { "    step\($0)()" }.joined(separator: "\n")
    #expect(check(source: "@MainActor\nfunc work() {\n\(many)\n}", rule: "stage-gaps")
        .map(\.line) == [1])
    for statement in [
        "return make(\n\(many)\n)",
        "make(\n\(many)\n)",
        "switch x {\ncase .a:\n\(many)\ndefault: break\n}",
        "if ready {\n\(many)\n}",
        "value\n" + (1...9).map { ".step\($0)()" }.joined(separator: "\n"),
    ] {
        #expect(check(source: "func work() {\n\(statement)\n}", rule: "stage-gaps").isEmpty)
    }
    #expect(check(source: "func work() {\n\(many)\n\nfinish()\n}", rule: "stage-gaps").isEmpty)
    #expect(check(source: "var value: Int {\n\(many)\nreturn 1\n}", rule: "stage-gaps").isEmpty)
    #expect(check(source: "let value = {\n\(many)\nreturn 1\n}", rule: "stage-gaps").isEmpty)
    #expect(check(source: "init() {\n\(many)\n}", rule: "stage-gaps").map(\.line) == [1])
}

// These 1-based lines are stage_insertions' zero-based outputs plus one.
@Test func formatterParity() {
    let samples: [(String, [Int])] = [
        ("func work() {\n    a()\n    b()\n    c()\n    return result\n}\n", [5]),
        ("func work() {\n    guard ready else {\n        return\n    }\n    act()\n}\n", [5]),
        ("func work() {\n    guard ready else {\n        return\n    }\n\n    act()\n}\n", []),
    ]
    for (source, lines) in samples {
        #expect(check(source: source, rule: "stage-gaps").map(\.line) == lines)
    }
}

@Test func stageBoundariesRespectDirectStatements() {
    #expect(check(source: "func f() {\nfirst()\nreturn 1\n}", rule: "stage-gaps").isEmpty)
    #expect(check(source: "func f() {\na()\nb()\nreturn 1\n}", rule: "stage-gaps")
        .map(\.line) == [4])
    #expect(check(source: "func f() {\na()\nb()\n\nreturn 1\n}", rule: "stage-gaps").isEmpty)
    #expect(check(
        source: "func f() {\na()\nb()\n// stylelint:enable unknown\nreturn 1\n}",
        rule: "stage-gaps",
    ).isEmpty)
    #expect(check(
        source: "func f() {\nguard a else { return }\nguard b else { return }\n}",
        rule: "stage-gaps",
    ).isEmpty)
    #expect(check(
        source: "func f() {\nif a {\nguard b else { return }\nact()\n}\n}",
        rule: "stage-gaps",
    ).map(\.line) == [4])
    #expect(check(
        source: "func f() {\nlet closure = {\nguard b else { return }\nact()\n}\n}",
        rule: "stage-gaps",
    ).isEmpty)
}

@Test(arguments: [
    ".one",
    "Kind.one",
    ".one(let value)",
    ".one(_)",
    "Kind.one(value: let x)",
    "let .one(value)",
    ".one where ready"
])
func enumDefaultsAreFlagged(pattern: String) {
    #expect(check(
        source: "switch value {\ncase \(pattern): break\ndefault: break\n}",
        rule: "default-in-switch",
    ).map(\.line) == [3])
}

@Test(arguments: [
    "\"one\"",
    "1",
    "(.one, .two)",
    "0...10",
    "is String",
    "let x",
    "let x as String",
    ".value(0)",
    ".value(\"literal\")",
    ".value(expected)",
    ".value(let x, 0)",
    "let .value(x, 0)"
])
func openDomainsAllowDefault(pattern: String) {
    #expect(check(
        source: "switch value {\ncase .one: break\ncase \(pattern): break\ndefault: break\n}",
        rule: "default-in-switch",
    ).isEmpty)
}

@Test func unknownAndDefaultOnlyAreAllowed() {
    #expect(check(
        source: "switch value { case .one: break; @unknown default: break }",
        rule: "default-in-switch",
    ).isEmpty)
    #expect(check(source: "switch value { default: break }", rule: "default-in-switch").isEmpty)
}

@Test func placementUsesQualifiedNamesAndProductionIdentifierTokens() {
    func findings(
        path: String,
        source: String,
        callers: String = "let state: ProfileViewModel.State",
    ) -> [Finding] {
        lint(sources: [path: source, "A.swift": callers, "B.swift": callers])
            .filter { $0.rule == "shared-type-placement" }
    }
    let nested = "extension ProfileViewModel { struct State {} }"
    #expect(findings(path: "Other.swift", source: nested)
        .map(\.message) == ["Review placement of ProfileViewModel.State, used in 2 other files."])
    #expect(findings(path: "ProfileViewModel+State.swift", source: nested).isEmpty)
    #expect(findings(path: "ProfileViewModel+Extra.swift", source: nested).isEmpty)
    #expect(findings(path: "ProfileViewModel.swift", source: nested).isEmpty)
    #expect(findings(
        path: "Other.swift",
        source: "private enum ProfileViewModel { struct State {} }",
    ).isEmpty)
    #expect(findings(
        path: "Other.swift",
        source: "fileprivate enum ProfileViewModel { struct State {} }",
    ).isEmpty)
    #expect(findings(
        path: "Other.swift",
        source: "extension ProfileViewModel { private struct State {} }",
    ).isEmpty)
    #expect(findings(
        path: "Other.swift",
        source: nested,
        callers: "// ProfileViewModel.State\nlet s = \"ProfileViewModel.State\"",
    ).isEmpty)
    #expect(findings(path: "Other.swift", source: nested, callers: "let state: State").isEmpty)
    #expect(findings(path: "UnitTests/Other.swift", source: nested).isEmpty)
    #expect(lint(sources: [
        "Other.swift": "struct Shared {}",
        "A.swift": "let s: Shared",
        "UnitTests/B.swift": "let s: Shared",
    ]).isEmpty)
    #expect(!findings(
        path: "Other.swift",
        source: "@MainActor\nactor State {}",
        callers: "let s: State",
    ).isEmpty)
    #expect(findings(
        path: "Other.swift",
        source: "@MainActor\nclass State {}",
        callers: "let s: State",
    ).first?.line == 1)
    #expect(Options().isTest(path: "UnitTests/A.swift"))
    #expect(!Options().isTest(path: "TestsSupport/A.swift"))
    #expect(Options(testSuffix: "Specs").isTest(path: "UnitSpecs/A.swift"))
}

private func external(
    source: String,
    lines: [Int] = [2],
    severity: Severity = .error,
    rule: String = "external-rule",
) -> [Finding] {
    lint(
        sources: ["Example.swift": source],
        external: ExternalFindings(
            rules: [rule: severity],
            findings: lines.map { Finding(
                path: "Example.swift",
                line: $0,
                rule: rule,
                message: "Example finding",
            ) },
        ),
    )
}

@Test func nextAndThisAndRangesSuppressOnlyTheirTargets() {
    let source = "// stylelint:disable:next external-rule - Reason\nstruct First {}\nstruct Second {} // stylelint:disable:this external-rule - Reason\nstruct Third {}"
    #expect(external(source: source, lines: [2, 3, 4]).map(\.line) == [4])
    let range = "// stylelint:disable external-rule - Reason\nfirst()\nsecond()\n// stylelint:enable external-rule\nthird()"
    #expect(external(source: range, lines: [2, 3, 5]).map(\.line) == [5])
    let result = lint(
        sources: ["Example.swift": range, "Other.swift": "first()"],
        external: ExternalFindings(
            rules: ["external-rule": .error],
            findings: [Finding(
                path: "Other.swift",
                line: 1,
                rule: "external-rule",
                message: "Other",
            )],
        ),
    )
    #expect(result.contains { $0.path == "Other.swift" })
}

@Test(arguments: [
    "@main",
    "// explanation",
    "@available(\n macOS 13, *\n)\n@MainActor\n// explanation"
])
func nextSpansAttributesAndComments(prefix: String) {
    let source = "// stylelint:disable:next external-rule - Entry point\n\(prefix)\nfinal class App {}"
    #expect(external(source: source, lines: [2, source.components(separatedBy: "\n").count])
        .isEmpty)
}

@Test(arguments: ["", " -", " -   ", " -reason"])
func missingReasonLeavesFinding(reason: String) {
    let result = external(source: "// stylelint:disable:next external-rule\(reason)\nact()")
    #expect(Set(result.map(\.rule)) == ["disable-without-reason", "external-rule"])
}

@Test(arguments: [
    "enable:next external-rule",
    "disable:previous external-rule - Reason",
    "enable external-rule",
    "disable external-rule - Reason"
])
func invalidOrUnmatchedRangesAreReported(directive: String) {
    #expect(external(source: "// stylelint:\(directive)\nact()")
        .contains { $0.rule == "invalid-suppression" })
}

@Test func unknownUnusedRepeatedAndNarrowestOwner() {
    #expect(external(source: "// stylelint:disable:next typo - Reason\nact()")
        .contains { $0.rule == "unknown-rule" })
    #expect(external(source: "// stylelint:disable:next stage-gaps - Reason\nact()")
        .contains { $0.rule == "unused-suppression" })
    let repeated = "// stylelint:disable external-rule - Reason\n// stylelint:disable external-rule - Reason\nact()\n// stylelint:enable external-rule"
    #expect(external(source: repeated, lines: [3]).map(\.rule) == ["invalid-suppression"])
    let narrow = "// stylelint:disable external-rule - Reason\n// stylelint:disable:next external-rule - Reason\nact()\n// stylelint:enable external-rule"
    let result = external(source: narrow, lines: [3])
    #expect(result.map(\.rule) == ["unused-suppression"])
    #expect(result.map(\.line) == [1])
    #expect(external(
        source: "struct X {\n// stylelint:disable:next external-rule - Wrong location\nlet x = 1\n}",
        lines: [1],
    ).count == 2)
}

@Test func onlyActualLineCommentsHaveDirectiveMeaning() {
    let source = #"""
    let text = "// stylelint:disable external-rule - Reason"
    let raw = #"// stylelint:disable unknown - Reason"#
    let multiline = """
    // stylelint:disable unknown
    """
    /* outer /* nested */
    // stylelint:disable external-rule - Reason
    */
    act()
    """#
    #expect(external(source: source, lines: [9]).map(\.rule) == ["external-rule"])
}

@Test func advisorySuppressionsNeverBecomeUnusedAndNotesRemainVisible() {
    #expect(external(
        source: "// stylelint:disable:next external-rule - Reason\nact()",
        lines: [],
        severity: .advisory,
    ).isEmpty)
    #expect(external(
        source: "// stylelint:disable:next external-rule - Reason\nact()",
        severity: .advisory,
    ).isEmpty)
    #expect(external(source: "act()", lines: [1], severity: .advisory).first?
        .formatted == "Example.swift:1: note: external-rule Example finding")
}

@Test func externalJSONMergesDeduplicatesAndValidatesRuleList() throws {
    let data = Data(
        #"{"version":1,"rules":{"other":"advisory","empty":"error"},"findings":[{"path":"Example.swift","line":2,"rule":"other","message":"Review"},{"path":"Example.swift","line":2,"rule":"other","message":"Review"}]}"#
            .utf8,
    )
    let decoded = try ExternalFindings.decode(data: data)
    let result = lint(
        sources: ["Example.swift": "// stylelint:disable:next empty - Reason\nact()"],
        external: decoded,
    )
    #expect(result.map(\.rule) == ["unused-suppression", "other"])
    #expect(result.last?.severity == .advisory)
    for json in [
        #"{"version":2,"rules":{},"findings":[]}"#,
        #"{"version":1,"rules":{},"findings":[{"path":"x","line":1,"rule":"unknown","message":"x"}]}"#,
        "{}",
        "bad",
    ] {
        #expect(throws: (any Error).self) { try ExternalFindings.decode(data: Data(json.utf8)) }
    }
}

@Test func multipleRulesAndIntegrityDiagnosticsStayIndependent() {
    let source = "// stylelint:disable:next external-rule, stage-gaps - Reason\nact()"
    #expect(external(source: source).map(\.rule) == ["unused-suppression"])
    let invalid = "// stylelint:disable:next unknown-rule - Reason\nact()"
    #expect(external(source: invalid, lines: [], rule: "unknown-rule")
        .map(\.rule) == ["unknown-rule"])
}

@Test func emptyRuleListAndExternalIntegrityCannotBeSuppressed() {
    #expect(external(source: "// stylelint:disable:next , - Reason\nact()", lines: [])
        .map(\.rule) == ["invalid-suppression"])
    let findings = external(
        source: "act()",
        lines: [1],
        severity: .advisory,
        rule: "invalid-suppression",
    )
    #expect(findings.first?.severity == .error)
}

// An unavailable index keeps valid directives quiet; an active index checks usage.
@Test func singleUseSuppressionsRespectIndexAvailability() {
    let source = "// stylelint:disable:next single-use-internal - Framework entry point\nstruct Entry {}"
    #expect(lint(sources: ["Example.swift": source]).isEmpty)
    #expect(external(source: source, lines: [], rule: "single-use-internal")
        .map(\.rule) == ["unused-suppression"])
    #expect(external(source: source, rule: "single-use-internal").isEmpty)
    #expect(external(source: "struct Entry {}", lines: [1], rule: "single-use-internal")
        .first?.severity == .error)
}

@Test func multiConditionLayoutAcceptsSeparateLevelsAndNestedCommas() {
    let lists = [
        "let a,\n    let b",
        "case let .loaded(a, b) = state,\n    ready",
        "let pair = (a, b),\n    pair.0 > 0",
        "let value = Dictionary<String, Int>(),\n    ready",
        "call(a: 1, b: 2),\n    ready",
        "text == \",{}\",\n    ready",
        "items.contains(where: { a, b in a == b }),\n    ready",
        "(items.contains { value in\n        value.isReady\n    }),\n    ready",
        "let a, // first input\n    let b // second input",
        "#available(iOS 17, macOS 14, *),\n    ready",
    ]
    for list in lists {
        for keyword in ["guard", "if", "while"] {
            let opening = keyword == "guard" ? "else {" : "{"
            let source = "\(keyword) // reason\n    \(list)\n\(opening) // body\n    return\n}"
            #expect(check(source: source, rule: "condition-layout").isEmpty, "\(source)")
            // Ensure each fixture really parses as multiple conditions, not a
            // single condition followed by an accidentally parsed body.
            let compact = "\(keyword) \(list)\n\(opening)\n    return\n}"
            #expect(
                check(source: compact, rule: "condition-layout").map(\.line) == [1],
                "\(compact)",
            )
        }
    }
    let chain = "if ready {\n    act()\n} else if\n    let a,\n    let b\n{\n    act()\n}"
    #expect(check(source: chain, rule: "condition-layout").isEmpty)
}

@Test func singleConditionsAndTheirNestedCommasAreUnchanged() {
    for condition in [
        "ready",
        "let a",
        "case let .loaded(a, b) = state",
        "(a, b) == pair",
        "let x = Dictionary<String, Int>()",
        "call(a: 1, b: 2)",
        "items.contains(where: { a, b in a == b })",
        "text == \",{}\"",
        "#available(iOS 17, macOS 14, *)",
    ] {
        for keyword in ["guard", "if", "while"] {
            let opening = keyword == "guard" ? "else {" : "{"
            #expect(check(
                source: "\(keyword) \(condition) \(opening) return }",
                rule: "condition-layout",
            ).isEmpty)
        }
    }
    #expect(check(
        source: "// if a, b {}\nlet text = \"while a, b {}\"",
        rule: "condition-layout",
    ).isEmpty)
}

@Test func multiConditionLayoutReportsOneFindingAtKeyword() {
    for source in [
        "guard let a, let b else { return }",
        "if let a, let b { act() }",
        "while a, b { act() }",
        "guard let a,\n    let b\nelse {\n    return\n}",
        "guard\n    let a, let b\nelse {\n    return\n}",
        "guard\nlet a,\nlet b\nelse {\n    return\n}",
        "guard\n    let a,\n      let b\nelse {\n    return\n}",
        "guard\n    let a,\n    let b else {\n    return\n}",
        "guard\n    let a,\n    let b\n    else {\n        return\n    }",
        "guard\n    let a,\n    let b\nelse\n{\n    return\n}",
        "if\n    a,\n    b\n{ act() }",
        "if\n    a\n    , b\n{\n    act()\n}",
    ] {
        let findings = check(source: "// heading\n" + source, rule: "condition-layout")
        #expect(findings.map(\.line) == [2], "\(source)")
        #expect(findings.first?.formatted
            .hasPrefix("Example.swift:2: warning: condition-layout") == true)
    }
    let chain = "if ready {\n    act()\n} else if a, b {\n    act()\n}"
    #expect(check(source: chain, rule: "condition-layout").map(\.line) == [3])
}

@Test func conditionLayoutUsesSharedSuppressionsAndChecksTestPaths() {
    let bad = "guard let a, let b else { return }"
    let directive = "// stylelint:disable:next condition-layout - Preserve a generated condition list.\n"
    #expect(lint(sources: ["Example.swift": directive + bad]).isEmpty)
    #expect(lint(sources: ["Example.swift": bad +
            " // stylelint:disable:this condition-layout - Generated list."]).isEmpty)
    #expect(lint(sources: ["Example.swift": "// stylelint:disable:next condition-layout\n" + bad])
        .contains { $0.rule == "disable-without-reason" })
    #expect(lint(sources: ["Example.swift": directive + "if ready { act() }"])
        .contains { $0.rule == "unused-suppression" })
    for path in ["Sources/A.swift", "AppTests/A.swift", "AppSpecs/A.swift"] {
        let findings = lint(sources: [path: bad], options: Options(testSuffix: "Specs"))
            .filter { $0.rule == "condition-layout" }
        #expect(findings.count == 1)
        #expect(findings.first?.path == path)
    }
}

@Test func conditionLayoutPreservesIndentationAndReportsNestedConditions() {
    let valid = "func run() {\n    guard\n        let a, // input\n        ready(a: a, b: 2)\n    else {\n        return\n    }\n}"
    #expect(check(source: valid, rule: "condition-layout").isEmpty)
    #expect(check(
        source: valid.replacingOccurrences(of: "    ", with: "\t"),
        rule: "condition-layout",
    ).isEmpty)
    let nested = "if\n    items.contains(where: { item in\n        if item.a, item.b { return true }\n        return false\n    }),\n    ready\n{\n    act()\n}"
    #expect(check(source: nested, rule: "condition-layout").map(\.line) == [3])
    let range = "// stylelint:disable condition-layout - Generated block.\nguard a, b else { return }\nif a, b { act() }\n// stylelint:enable condition-layout"
    #expect(lint(sources: ["Example.swift": range]).isEmpty)
}

@Test func multilineStatementsRequireGapsAtTheirFirstLine() {
    let call = "    present(\n        screen,\n        animated: false,\n    )"
    let middle = "func show() {\n    prepare()\n" + call + "\n    notify()\n}"
    let finding = check(source: middle, rule: "multiline-statement-spacing")
    #expect(finding.map(\.line) == [3])
    #expect(finding.first?.message.contains("before and after") == true)
    #expect(finding.first?.formatted
        .hasPrefix("Example.swift:3: warning: multiline-statement-spacing") == true)
    let spaced = "func show() {\n    prepare()\n\n" + call + "\n\n    notify()\n}"
    #expect(check(source: spaced, rule: "multiline-statement-spacing").isEmpty)
    #expect(check(source: "func show() {\n" + call + "\n}", rule: "multiline-statement-spacing")
        .isEmpty)
    #expect(check(
        source: "func show() {\n" + call + "\n    notify()\n}",
        rule: "multiline-statement-spacing",
    )
    .first?.message.contains("after") == true)
    #expect(check(
        source: "func show() {\n    prepare()\n" + call + "\n}",
        rule: "multiline-statement-spacing",
    )
    .first?.message.contains("before") == true)
    #expect(check(
        source: "func show() {\n" + call + "\n" + call + "\n}",
        rule: "multiline-statement-spacing",
    )
    .map(\.line) == [2, 6])
    #expect(check(
        source: "func show() {\n" + call + "\n\n" + call + "\n}",
        rule: "multiline-statement-spacing",
    ).isEmpty)
}

@Test func multilineAssignmentsReturnsAndExpressionsAreStatements() {
    for statement in [
        "let value = make(\n    input: source\n)",
        "var value = make(\n    input: source\n)",
        "value = make(\n    input: source\n)",
        "service\n    .prepare()\n    .finish()",
        "return make(\n    input: source\n)",
        "throw Failure(\n    reason: problem\n)",
    ] {
        #expect(
            check(
                source: "func work() {\nprepare()\n" + statement + "\n}",
                rule: "multiline-statement-spacing",
            )
            .map(\.line) == [3],
            "\(statement)",
        )
    }
}

@Test func spacingTreatsCommentsAsAttachedToTheFollowingStatement() {
    let call = "call(\n    input: value\n)"
    for comment in ["// reason", "// first\n// second", "/* reason\n\ncontinued */"] {
        let bad = "func work() {\nprepare()\n" + comment + "\n" + call + "\n}"
        #expect(check(source: bad, rule: "multiline-statement-spacing").count == 1)
        let good = "func work() {\nprepare()\n\n" + comment + "\n" + call + " // result\n}"
        #expect(check(source: good, rule: "multiline-statement-spacing").isEmpty)
        let next = "func work() {\n" + call + "\n" + comment + "\nfinish()\n}"
        #expect(check(source: next, rule: "multiline-statement-spacing").map(\.line) == [2])
    }
    // A blank between comment and call detaches the comment; the call already
    // has its required leading gap.
    let detached = "func work() {\nprepare()\n// detached\n\n" + call + "\n}"
    #expect(check(source: detached, rule: "multiline-statement-spacing").isEmpty)
    let trailing = "func work() {\n" + call + " /* result\ncontinued */\nfinish()\n}"
    #expect(check(source: trailing, rule: "multiline-statement-spacing").map(\.line) == [2])
}

@Test func controlBlocksNeedGapsButDeclarationsWithBodiesDoNot() {
    for block in [
        "if ready {\n    act()\n}",
        "guard ready else {\n    return\n}",
        "while ready {\n    act()\n}",
        "for item in items {\n    act()\n}",
        "repeat {\n    act()\n} while ready",
        "switch state {\ncase .ready: act()\ndefault: break\n}",
        "do {\n    try act()\n} catch {\n    recover()\n}",
        "defer {\n    cleanup()\n}",
        "func helper() {\n    act()\n}",
        "var value: Int {\n    1\n}",
        "return if ready {\n    1\n} else {\n    2\n}",
        "return switch state {\ncase .ready: 1\ndefault: 2\n}",
        "let value = if ready {\n    1\n} else {\n    2\n}",
        "let value = switch state {\ncase .ready: 1\ndefault: 2\n}",
    ] {
        let findings = check(
            source: "func work() {\nprepare()\n" + block + "\nfinish()\n}",
            rule: "multiline-statement-spacing",
        )
        if block.hasPrefix("func ") || block.hasPrefix("var value:") {
            #expect(findings.isEmpty, "\(block)")
        } else {
            #expect(findings.map(\.line) == [3], "\(block)")
            #expect(check(
                source: "func work() {\n" + block + "\n}",
                rule: "multiline-statement-spacing",
            ).isEmpty)
            #expect(check(
                source: "func work() {\nprepare()\n\n" + block + "\n\nfinish()\n}",
                rule: "multiline-statement-spacing",
            ).isEmpty)
        }
    }
}

@Test func literalAndClosureBodyNewlinesDoNotMakeTheOuterStatementMultiline() {
    let literal = "let text = \"\"\"\nhello\nworld\n\"\"\""
    for statement in [
        literal,
        "let text = #\"\"\"\nhello\nworld\n\"\"\"#",
        "call {\n    act()\n}",
        "call(first: {\n    act()\n})",
        "let action = {\n    act()\n}",
        "call {\n    act()\n} completion: {\n    finish()\n}",
    ] {
        #expect(
            check(
                source: "func work() {\nprepare()\n" + statement + "\nfinish()\n}",
                rule: "multiline-statement-spacing",
            ).isEmpty,
            "\(statement)",
        )
    }
    let wrapped = "call(\n    input: value\n) {\n    act()\n}"
    #expect(check(
        source: "func work() {\nprepare()\n" + wrapped + "\n}",
        rule: "multiline-statement-spacing",
    ).map(\.line) == [3])
    let nested = "call {\n    prepare()\n    make(\n        input: value\n    )\n}"
    #expect(check(source: nested, rule: "multiline-statement-spacing").map(\.line) == [3])
}

@Test func caseBodiesAndConditionalCompilationBranchesHaveOwnBoundaries() {
    let call = "call(\n    input: value\n)"
    let cases = "switch state {\ncase .ready:\n" + call + "\ncase .waiting:\n" + call + "\ndefault: break\n}"
    #expect(check(source: cases, rule: "multiline-statement-spacing").isEmpty)
    let branch = "func work() {\n#if DEBUG\n" + call + "\n#else\n" + call + "\n#endif\n}"
    #expect(check(source: branch, rule: "multiline-statement-spacing").isEmpty)
    let caseMiddle = "switch state {\ncase .ready:\nprepare()\n" + call + "\nfinish()\ndefault: break\n}"
    #expect(check(source: caseMiddle, rule: "multiline-statement-spacing").map(\.line) == [4])
    let branchMiddle = "func work() {\n#if DEBUG\nprepare()\n" + call + "\nfinish()\n#endif\n}"
    #expect(check(source: branchMiddle, rule: "multiline-statement-spacing").map(\.line) == [4])
}

@Test func statementSpacingSupportsSharedSuppressionsInAppAndTests() {
    let source = "func work() {\nprepare()\n// stylelint:disable:next multiline-statement-spacing - Keep generated steps together.\ncall(\n    input: value\n)\nfinish()\n}"
    #expect(lint(sources: ["Example.swift": source]).filter { $0.rule != "stage-gaps" }.isEmpty)
    let bad = "func work() {\nprepare()\ncall(\n    input: value\n)\n}"
    for path in ["Sources/A.swift", "AppTests/A.swift", "AppSpecs/A.swift"] {
        let findings = lint(sources: [path: bad], options: Options(testSuffix: "Specs"))
            .filter { $0.rule == "multiline-statement-spacing" }
        #expect(findings.map(\.line) == [3])
        #expect(findings.first?.path == path)
    }
}
