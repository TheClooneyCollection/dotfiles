import StyleLintCore
import Testing

private func layoutFindings(_ source: String, rule: String) -> [Finding] {
    lint(sources: ["Example.swift": source]).filter { $0.rule == rule }
}

@Test func configurationStatementOrderUsesKeyPathsAndParagraphs() {
    let bad = "func configure() {\n    button.accessibilityLabel = title\n    button.isEnabled = ready\n}"
    #expect(layoutFindings(bad, rule: "statement-order").map(\.line) == [2])
    let good = "func configure() {\n    button.isEnabled = ready\n    button.accessibilityLabel = title\n    button.configuration?.title = title\n}"
    #expect(layoutFindings(good, rule: "statement-order").isEmpty)
    #expect(layoutFindings(
        bad.replacingOccurrences(of: "    button.isEnabled", with: "\n    button.isEnabled"),
        rule: "statement-order",
    ).isEmpty)
    #expect(layoutFindings("func work() {\n    b.x = 1\n    a.x = 2\n}", rule: "statement-order")
        .isEmpty)
    #expect(layoutFindings(
        "func work() {\n    panel.configure(value: 1)\n    x.configure(value: 2)\n}",
        rule: "statement-order",
    ).isEmpty)
    #expect(layoutFindings(
        "func work() {\n    a.setValue(\n        1\n    )\n    panel.setValue(2)\n}",
        rule: "statement-order",
    ).isEmpty)
}

@Test func statementOrderLeavesDependenciesAndUnknownEffectsToReview() {
    for body in [
        "a.longer = b.x\n    b.x = 1",
        "button.configuration = configuration\n    button.configuration?.title = title",
        "button.setTitle(title)\n    button.configure(value: 1)",
        "panel.removeFromSuperview()\n    x.addSubview(panel)",
        "button.longer = make()\n    button.x = 1",
        "button.longer = 1\n    // Preserve setup stage.\n    button.x = 2",
    ] {
        #expect(layoutFindings("func work() {\n    " + body + "\n}", rule: "statement-order")
            .isEmpty)
    }
    #expect(layoutFindings(
        "init(longer: Int, a: Int) {\nself.longer = longer\nself.a = a\n}",
        rule: "statement-order",
    ).isEmpty)
    let source = "func work() {\n// stylelint:disable:next statement-order - Property observers require this order.\nbutton.longer = 1\nbutton.x = 2\n}"
    #expect(lint(sources: ["Example.swift": source]).isEmpty)
}

@Test func constraintStatementsUseTheConstraintChainOnly() {
    let bad = "view.snp.makeConstraints { make in\n    make.leading.trailing.equalToSuperview().inset(8)\n    make.top.equalToSuperview()\n}"
    #expect(layoutFindings(bad, rule: "statement-order").map(\.line) == [2])
    let good = "view.snp.updateConstraints { make in\n    make.top.equalToSuperview()\n    make.bottom.equalToSuperview()\n    make.leading.trailing.equalToSuperview()\n}"
    #expect(layoutFindings(good, rule: "statement-order").isEmpty)
    #expect(layoutFindings(
        bad.replacingOccurrences(of: ".snp.makeConstraints", with: ".perform"),
        rule: "statement-order",
    ).isEmpty)
}

@Test func superCallsAndLocalDeclarationsEndTheirParagraph() {
    for body in [
        "super.prepare()\nconfigure()",
        "super.init()\nconfigure()",
        "let stack = Stack()\nstack.axis = .vertical",
        "var value = 1\nuse(value)",
    ] {
        #expect(layoutFindings("func work() {\n" + body + "\n}", rule: "step-paragraph-spacing")
            .map(\.line) == [2])
    }
    for body in [
        "super.prepare()",
        "let value = 1",
        "let a = 1\nlet b = 2",
        "let stack = Stack()\n\nstack.axis = .vertical",
        "super.prepare()\n\n// Configure the view.\nconfigure()",
    ] {
        #expect(layoutFindings("func work() {\n" + body + "\n}", rule: "step-paragraph-spacing")
            .isEmpty)
    }
    let comment = "func work() {\nsuper.prepare()\n// Configure the view.\nconfigure()\n}"
    #expect(layoutFindings(comment, rule: "step-paragraph-spacing").map(\.line) == [2])
    let suppressed = "func work() {\n// stylelint:disable:next step-paragraph-spacing - Generated setup.\nlet x = 1\nuse(x)\n}"
    #expect(lint(sources: ["Example.swift": suppressed]).isEmpty)
    #expect(lint(sources: ["AppTests/Example.swift": "func work() {\nlet x = 1\nuse(x)\n}"])
        .contains { $0.rule == "step-paragraph-spacing" })
}

@Test func adjacentBlocksNeedOneGapAndSingleLineBlocksAreUnchanged() {
    let source = "func work() {\nif ready {\n    act()\n}\nwhile ready {\n    act()\n}\n}"
    #expect(layoutFindings(source, rule: "multiline-statement-spacing").map(\.line) == [2, 5])
    #expect(layoutFindings(
        source.replacingOccurrences(of: "}\nwhile", with: "}\n\nwhile"),
        rule: "multiline-statement-spacing",
    ).isEmpty)
    #expect(layoutFindings(
        "func work() {\nprepare()\nif ready { act() }\nfinish()\n}",
        rule: "multiline-statement-spacing",
    ).isEmpty)
    let chain = "func work() {\nif ready {\n    act()\n} else {\n    recover()\n}\n}"
    #expect(layoutFindings(chain, rule: "multiline-statement-spacing").isEmpty)
}

@Test func trailingClosureBodiesUseSeparateLines() {
    for source in [
        "items.map { $0.name }",
        "run { act() }",
        "run {\nact() }",
        "run { act()\n}",
        "run {\nact()\n} completion: { finish() }",
    ] {
        #expect(layoutFindings(source, rule: "trailing-closure-layout").count == 1)
    }
    for source in [
        "run {}",
        "let transform = { $0.name }",
        "run(body: { act() })",
        "run { value in\nact(value)\n} completion: {\nfinish()\n}",
    ] {
        #expect(layoutFindings(source, rule: "trailing-closure-layout").isEmpty)
    }
    let source = "run { act() }"
    #expect(lint(sources: ["ExampleTests/Example.swift": source])
        .count(where: { $0.rule == "trailing-closure-layout" }) == 1)
    let suppressed =
        "// stylelint:disable:next trailing-closure-layout - Preserve generated callback layout.\n" +
        source
    #expect(layoutFindings(suppressed, rule: "trailing-closure-layout").isEmpty)
}

@Test func reviewExceptionsShareLintAndFormatterBehavior() {
    for source in [
        "#expect(store.access { $0.records } == expected)",
        "consume((view as? View).map { [$0] } ?? [])",
        "consume(value: items.map { $0.name })",
    ] {
        #expect(layoutFindings(source, rule: "trailing-closure-layout").isEmpty)
        #expect(format(source: source, rules: ["trailing-closure-layout"]) == source)
    }
    let separateObjects = "func work() {\nlabel.alpha = 1\nlabel.textColor = .red\nview.alpha = 1\n}"
    #expect(layoutFindings(separateObjects, rule: "statement-order").isEmpty)
    #expect(format(source: separateObjects, rules: ["statement-order"]) == separateObjects)
    let mixedParagraph = "func work() {\nlabel.textColor = .red\nlabel.alpha = 1\nview.alpha = 1\n}"
    #expect(layoutFindings(mixedParagraph, rule: "statement-order").count == 1)
    #expect(format(source: mixedParagraph, rules: ["statement-order"]) == mixedParagraph)
    for prefix in ["try await ", "await ", "try? "] {
        let source = "func work() async throws {\n" + prefix + "super.prepare()\nconfigure()\n}"
        #expect(layoutFindings(source, rule: "step-paragraph-spacing").count == 1)
        #expect(layoutFindings(format(source: source), rule: "step-paragraph-spacing").isEmpty)
    }
    let accessor = "var value: Int {\nlet result = make()\nreturn result\n}"
    #expect(layoutFindings(accessor, rule: "step-paragraph-spacing").count == 1)
    #expect(layoutFindings(format(source: accessor), rule: "step-paragraph-spacing").isEmpty)
    let condition = "func work() -> Int {\n    return if\n        a,\n        b\n    {\n        1\n    } else {\n        2\n    }\n}"
    #expect(layoutFindings(condition, rule: "condition-layout").isEmpty)
}
