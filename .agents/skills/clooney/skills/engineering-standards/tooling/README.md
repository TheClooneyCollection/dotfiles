# Style tooling

SwiftFormat, SwiftLint and two style scripts that check the layout and structure rules in this skill's references. Copy them into a Swift or Xcode project; nothing here is wired into the Xcode build.

## Set up a project

1. Install the tools: `brew install swiftformat swiftlint`. Python 3 and a Swift 6.2 toolchain must be on `PATH`.
2. From this folder, copy into the project root (the folder that holds the `.xcodeproj`):
   - `swiftformat` to `.swiftformat`, `swiftlint.yml` to `.swiftlint.yml`;
   - `swiftlint-tests.yml` to `<TestsFolder>/.swiftlint.yml` (looser thresholds for tests; SwiftLint picks it up by nested discovery, so the wrappers never pass `--config`);
   - the whole `scripts/` folder.
3. Ignore `build/`, `.build/` and `scripts/__pycache__/`.
4. Run `scripts/format.sh` to fix what can be fixed, then `scripts/lint.sh` to check. Lint exits non-zero on any warning.

The first run compiles swift-syntax and IndexStoreDB (a few minutes); later runs reuse `scripts/StyleLint/.build/`. Both wrappers also run `xcodebuild build-for-testing` to produce an index store, so test callers count as references.

## Configuration

Both wrappers source `scripts/style-env.sh`. Defaults suit one Xcode project with one scheme of the same name:

| Variable | Default |
| --- | --- |
| `STYLE_PATHS` | Top-level folders holding Swift files (`scripts/style-paths.sh`), skipping hidden folders, `build`, `DerivedData`, `scripts` and `*.xcodeproj`. Paths with spaces are unsupported. |
| `STYLE_PROJECT` | The only `./*.xcodeproj`. |
| `STYLE_SCHEME` | The project name without `.xcodeproj`. |
| `STYLE_XCODE_DESTINATION` | `generic/platform=iOS Simulator` |
| `STYLE_INDEX_STORE` | Built under `build/Index.noindex/DataStore`; set it to reuse a fresh index and skip the build. |

A test file is one under a folder whose name ends in `Tests` (`--test-suffix` on `style_lint.py` and `style-lint-syntax`).

## What runs

- `lint.sh`: SwiftFormat `--lint`, SwiftLint `--strict`, `style_format.py --check`, then the style rules. It runs every step even after a failure.
- `format.sh`: SwiftLint `--fix`, SwiftFormat, `style_format.py`, SwiftFormat again, then reports what is left to fix by hand.
- `style_lint.py` emits raw findings as JSON. `style-lint-syntax` (the Swift package in `scripts/StyleLint`) adds the syntax rules (`stage-gaps`, `default-in-switch`, `shared-type-placement`) and `single-use-internal` from the index store, applies suppressions for every rule, and prints `path:line: warning: rule message`.
- `single-use-internal` sees only the configuration that was built: code behind other `#if` branches or reached only through reflection can be reported wrongly. Suppress it there with a reason.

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
