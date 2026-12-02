# Multiline layout

Make nested structure visible while keeping complete short expressions compact.

17. **Show each level.** Keep a complete short call, declaration or single condition on one line when it fits. Once it spans lines, show each item and nesting level separately. Swift forms:

    **Step paragraphs.** Split function bodies by step: one step per paragraph, with a blank line between paragraphs. Keep creating related values together, then storing them, presenting and notifying as separate steps. A `super.x()` call is its own paragraph. Separate a local declaration from the statements configuring it; use one object per configuration paragraph, keeping its consecutive configuration together. `step-paragraph-spacing` checks the blank after a super call (including `try`/`await`) and between a local `let`/`var` declaration and a following non-declaration; other step boundaries remain review decisions. Step boundaries are semantic and reviewed; independent statements within each paragraph follow the key-path order in rule 15.

    ```swift
    func show(item: Item) {
        let model = makeModel(item: item)
        let screen = DetailScreen(model: model)

        self.model = model
        self.screen = screen

        navigationController.pushViewController(screen, animated: false)

        onNavigation?(.itemShown)
    }
    ```

    **Multiline statement spacing.** Leave a blank line before and after a multiline call, assignment, expression or control-flow block, except at the start or end of its block. Keep directly attached comments with their statement; consecutive multiline statements need a gap. Case bodies and `#if` branches are separate blocks. `multiline-statement-spacing` checks layout, not semantic steps. Fence multiline `for`/`if`/`guard`/`switch`/`while` blocks, including `repeat`, `do` and `defer`; an `else`/`catch` chain is one block. Declarations with bodies remain excluded; initialized `let`/`var` bindings and multiline return/throw expressions count. Newlines only inside a string literal or closure body do not make the surrounding statement multiline; wrapping its call or assignment still does.

    **Conditions.** For two or more conditions, put `guard`, `if` or `while` on its own line, each comma-separated condition on its own indented line, and `else {` or `{` on its own line aligned with the keyword. Conditional bodies span lines even when the condition list is short. Single-condition statements are unchanged by `condition-layout`. Commas inside patterns, tuples, generics, calls, strings or closures do not separate conditions. Keep `} else if` together, with its conditions below; trailing comments may stay on their lines. Nested condition expressions keep their own layout.

    ```swift
    guard
        case let .loaded(items) = state,
        !items.isEmpty
    else {
        return
    }
    ```

    **Arguments and parameters.** In a multiline call or declaration, put each argument or parameter on its own line with trailing commas. Trailing commas in argument and parameter lists need Swift 6.1 or later; on older toolchains, omit the final comma. Initializer parameters have no blank lines between groups, as in rule 15.

    **Nested calls.** If an inner call spans lines, expand its enclosing call too. Give each opening argument boundary and closing parenthesis its own nesting level and line; never combine closing parentheses as `))`.

    ```swift
    state = .loaded(
        ListContent(
            items: items,
            selection: nil,
        ),
    )
    ```

    **Trailing closures.** Put every nonempty trailing closure body on separate lines, with its closing brace on its own line (`trailing-closure-layout`). This includes single-expression and additional trailing closures; empty closures and closures passed inside argument parentheses are exempt, including descendant trailing calls inside function or macro argument closures.

    **Wrapped member chains.** Once a chain wraps, put each `.member` on its own line and expand the final call’s arguments, one per line. SwiftLint’s enabled `multiline_function_chains` checks chained calls; property members and expanding an otherwise single-line final argument list need review. SwiftFormat formats argument lists once they wrap; it does not enforce those two cases.
