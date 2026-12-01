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

These entries run both tools even if the first fails. SwiftLint discovers the root and nested test configurations.

## Our style scripts

| Entry | Runs |
| --- | --- |
| `scripts/style-check.sh` | `style_format.py --check`, `style_lint.py --json`, then `style-lint-syntax` with the available index store. |
| `scripts/style-fix.sh` | `style_format.py`, SwiftFormat to normalize whitespace, then the same checks and report as `style-check.sh`. |

`style_lint.py` emits raw findings as JSON. `style-lint-syntax` (the Swift package in `scripts/StyleLint`) adds the syntax rules (`stage-gaps`, `default-in-switch`, `shared-type-placement`) and `single-use-internal` from the index store, applies suppressions for every rule, and prints `path:line: warning: rule message`.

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
