# Style tooling

Standard SwiftFormat and SwiftLint tools, plus our custom style scripts that check the layout and structure rules in this skill's references. Copy them into a Swift or Xcode project; nothing here is wired into the Xcode build.

## Set up a project

1. Install the tools: `brew install swiftformat swiftlint`. For the custom style entries, Python 3 and a Swift 6.2 toolchain must also be on `PATH`.
2. From this folder, copy into the project root (the folder that holds the `.xcodeproj`):
   - `swiftformat` to `.swiftformat`, `swiftlint.yml` to `.swiftlint.yml`;
   - `swiftlint-tests.yml` to each test folder’s `.swiftlint.yml` (for example, `AppTests/.swiftlint.yml` and `AppUITests/.swiftlint.yml`) (looser thresholds for tests; SwiftLint picks it up by nested discovery, so the wrappers never pass `--config`);
   - the whole `scripts/` folder.
3. Ignore `build/`, `.build/` and `scripts/__pycache__/`.
4. Run `scripts/format.sh`, then `scripts/lint.sh` for standard formatting and linting.
5. Run `scripts/style-fix.sh`, then `scripts/style-check.sh` for this skill’s custom rules. Check entries exit non-zero on findings. Both fix entries also exit non-zero when their tools still report issues requiring hand fixes.

Only the `style-*` entries compile swift-syntax and IndexStoreDB on first use (a few minutes); later runs reuse `scripts/StyleLint/.build/`. They also run `xcodebuild build-for-testing` when an Xcode project is available, so test callers count as references. The standard entries need neither Python nor the Swift package or an index build.

## Configuration

Only `style-check.sh` and `style-fix.sh` source `scripts/style-env.sh`. All four entries use `STYLE_PATHS`; the remaining variables apply only to the custom style entries. Defaults suit one Xcode project with one scheme of the same name:

| Variable | Default |
| --- | --- |
| `STYLE_PATHS` | Top-level folders holding Swift files (`scripts/style-paths.sh`), skipping hidden folders, `build`, `DerivedData`, `scripts` and `*.xcodeproj`. Paths with spaces are unsupported. |
| `STYLE_PROJECT` | The only `./*.xcodeproj`; if there is no single project, set `STYLE_PROJECT`/`STYLE_SCHEME` or `STYLE_INDEX_STORE`, otherwise `single-use-internal` is skipped. |
| `STYLE_SCHEME` | The project name without `.xcodeproj`. |
| `STYLE_XCODE_DESTINATION` | `generic/platform=iOS Simulator` |
| `STYLE_INDEX_STORE` | Built under `build/Index.noindex/DataStore`; set it to reuse a fresh index and skip the build. |

A test file is one under a folder whose name ends in `Tests` (`--test-suffix` on `style_lint.py` and `style-lint-syntax`).

## Standard tools

| Entry | Runs |
| --- | --- |
| `scripts/lint.sh` | SwiftFormat `--lint`, then SwiftLint `--strict`. |
| `scripts/format.sh` | SwiftLint `--fix`, then SwiftFormat. |

SwiftFormat’s `blankLinesAfterGuardStatements` is disabled because it removes the gaps required between multiline guard blocks. These entries run both tools even if the first fails. SwiftLint discovers the root and nested test configurations.

## Our style scripts

| Entry | Runs |
| --- | --- |
| `scripts/style-check.sh` | `style_format.py --check`, `style-lint-syntax --check-format`, `style_lint.py --json`, then `style-lint-syntax` with the available index store. |
| `scripts/style-fix.sh` | `style_format.py`, `style-lint-syntax --fix`, SwiftFormat to normalize whitespace, then the same checks and report as `style-check.sh`. |

`style_lint.py` emits raw findings as JSON. `style-lint-syntax` (the Swift package in `scripts/StyleLint`) adds the syntax rules (`stage-gaps`, `default-in-switch`, `shared-type-placement`, `condition-layout`, `multiline-statement-spacing`, `statement-order`, `step-paragraph-spacing`, `trailing-closure-layout`) and `single-use-internal` from the index store, applies suppressions for every rule, and prints `path:line: warning: rule message`.

`param-order` checks internal parameter names, `property-order` checks stored property names, and `no-default-params` reports each app-source default parameter at its source line. Test paths (directories ending in `Tests`, or the configured `--test-suffix`) may use defaults for fixtures and test doubles; ordering rules still apply. Ordering follows [structure.md](../references/structure.md), including init alignment with stored-property responsibility groups. If a group order conflicts with name-length checking and reports `param-order`, place `// stylelint:disable:next param-order - Keep dependency and callback groups aligned with stored properties.` immediately above `init`. Group meaning remains a review decision. A grouped init passes without suppression when every checked parameter is recognized as a stored property and its groups/items follow the recognized name order. If any parameter is missing from that property list, the lint falls back to global name order (with the natural-pair and single-trailing-closure exceptions). Inline type attributes such as `@MainActor final class` preserve recognition of the first stored property; they require no init suppression. Multiple closures do not themselves disable recognized property groups. The Python formatter reorders independent literal property groups; signature and call-site changes require review. The lexical checker recognizes overrides, common framework callbacks, equality, Codable signatures and matching same-file protocol witnesses. Owned protocol requirements are checked at their declaration. For other external protocol witnesses, suppress `param-order` with the protocol requirement as the reason. Static properties are excluded from instance-property grouping. Class properties count as injected only when an initializer of that class assigns them; uninitialized struct fields also count because of the memberwise initializer. Responsibility boundaries, multiline or attributed stored declarations (including `@Published`), `weak`/`lazy`/`unowned` properties, and dependency typealias/live-wiring correspondence need review. Unsupported declarations split the recognized groups, so a group-order finding across one is a review prompt, not evidence of a semantic group boundary.

`condition-layout` uses SwiftSyntax to check multi-condition `guard`, `if` and `while` headers in app and test sources. The keyword, each indented condition and the aligned opening (`else {` or `{`) occupy separate lines; nested expression commas are ignored. It reports one `path:line` finding at the keyword and uses the shared reasoned suppressions. Single-condition headers are unchanged.

`multiline-statement-spacing` checks blank lines around multiline calls, assignments, expressions and control-flow blocks in app and test blocks, including case bodies and conditional-compilation branches. It reports one finding at the statement’s first line, naming the missing side(s), and uses shared suppressions. Boundary statements need no outside gap; comments stay attached, and newlines inside strings or closures alone do not count. Multiline control-flow blocks (including `repeat`, `do`, `defer` and return/assigned if/switch expressions) are fenced; a full else/catch chain is one statement. Declarations with bodies remain excluded. Semantic step paragraphs remain a review rule.

`statement-order` checks adjacent simple member assignments with call-free right sides and recognizable `set…`/`configure` calls on distinct receivers. Blank lines, comments, different receiver roots, multiline and unsupported statements break a run; sorting never interleaves objects. Read/write dependencies, overlapping writes and calls sharing a receiver are left to review; property-observer or other hidden effects need a reasoned suppression. SnapKit `makeConstraints`/`updateConstraints`/`remakeConstraints` closures use the constraint chain before the relation call. Unknown calls are not presumed independent. Init assignments to `self` retain stored-property order.

`step-paragraph-spacing` checks the gap after a `super` call (including `try`/`await`) and after a local `let`/`var` declaration followed by a non-declaration. Function, closure and computed/accessor bodies are covered. Consecutive declarations and the end of a block need no extra gap; leading comments stay with the next statement. App and test sources use the same rule and suppressions. Grouping all configuration of an object remains a semantic review.

The syntax formatter (`style-lint-syntax --fix`, or `--check-format` without writes) inserts missing `step-paragraph-spacing` and `multiline-statement-spacing` gaps. It shares lint recognition and suppressions, preserves attached comments and literal contents, and leaves same-line statements, malformed input and files containing lone CR line endings for review (LF and CRLF are supported).

`trailing-closure-layout` fixes insert body/closing-brace line breaks with the enclosing indentation. Closures containing comments remain unchanged for review; strings and closure signatures are preserved.

`statement-order` is lint-only: fix findings by hand after checking setter side effects and aliasing. Where order matters (such as setting a slider range before its clamped value, observers or aliases), use `// stylelint:disable:next statement-order - <reason>`. The formatter never reorders executable statements.

An existing `STYLE_INDEX_STORE` skips the Xcode build. Without an available index store, checks still run but report that `single-use-internal` was skipped. That rule sees only the configuration that was built: code behind other `#if` branches or reached only through reflection can be reported wrongly. Suppress it there with a reason.

## Suppressions

Exceptions live beside the code as line comments, and each needs a reason:

```swift
// stylelint:disable:next single-use-internal - UIKit creates this entry point.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

func render() {} // stylelint:disable:this single-use-internal - Called through a selector.

// stylelint:disable default-in-switch - The external state space is open.
switch externalState {
default: break
}
// stylelint:enable default-in-switch
```

- `next` reaches the first following line that is not only attributes or comments. `this` is the comment's own line. A `disable` / `enable` pair covers both boundary lines.
- Declaration findings start at the declaration, including attributes, so a directive directly above it always matches.
- Lint reports `disable-without-reason`, `unknown-rule`, `invalid-suppression` and `unused-suppression`; these cannot be suppressed. Remove a suppression once its violation is fixed.
- SwiftLint rules keep SwiftLint's own `// swiftlint:disable:next rule - reason` comments.

## Changing the tooling

This folder is the source. Change it here first, then copy it into projects, so projects do not drift. Tests: `python3 -m unittest discover -s scripts -v` and `swift test --package-path scripts/StyleLint`, run from a copy of this folder.
