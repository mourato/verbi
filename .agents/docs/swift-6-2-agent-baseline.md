# Swift 6.2 Agent Baseline

Verbi's owned Xcode configurations and the VerbiCore package use
Swift 6.2, complete strict concurrency checking, and explicit
`SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`. UI and lifecycle boundaries keep
their explicit `@MainActor` annotations. This baseline does not change product
behavior, persistence formats, or public APIs.

## Toolchain

Validation uses Xcode 27.3 (Swift 6.4 compiler) on the Mac and on GitHub:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer AGENT=1 make build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer AGENT=1 make test-full
```

Xcode 26.6 does not compile the app: the compiler reports "failed to produce
diagnostic for expression" in `MeetingReminderCoordinator.swift`. The SwiftSyntax
602.0.0 link failure seen with the Xcode 27.0 beta does not occur with 27.3. Do
not add a product workaround; rerun with the supported `DEVELOPER_DIR` above.

## Formatter and lint

`make lint`, `make lint-fix`, and `make format` read the shared Swift baseline
in `${AGENT_CONFIG_HOME:-~/.agents}/skills/swift-conventions/config/`
(`.swiftlint.yml`, `.swiftformat`), passed with `--config`. The repository keeps
no copy of these files: that baseline is the only lint and format config. Codacy
runs no Swift linter for this repository.

`make lint` (and `AGENT=1 make lint`) are fail-closed: the Makefile forces
`STRICT_LINT=1`, so formatter, linter, and tool failures return non-zero even
when `STRICT_LINT=0` is inherited. Strict SwiftLint uses the tracked
`.swiftlint-baseline.json` to allow only the existing violations; new warnings
return non-zero. `make lint-report` is the explicitly named report-only loop
that shows the pre-existing 433 diagnostic warnings, primarily structural
budgets, number separators, and complexity. SwiftLint covers `App`,
`Packages/VerbiCore/Sources`, and `Packages/VerbiCore/Tests`; SwiftFormat
covers only `App` and `Packages/VerbiCore/Sources`, including in `FILES` runs,
because most test files predate the format gate. New source rewrites must be
justified by a compiler, concurrency, lint, or formatter diagnostic rather than
by speculative cleanup.

Changed-file iteration is available without a second workflow:

```bash
AGENT=1 make lint FILES="App/Changed.swift"
```

Ignored SwiftPM resolution files are local dependency caches. They are not
versioned, are not required for guidance validation, and are excluded from
external-input comparison unless deliberately tracked.

## Upgrade procedure

When upgrading Swift or Xcode, update the Xcode settings, `.swift-version`,
and this document together; change the formatter's `--swiftversion` in the
shared baseline. Run the full
formatter/lint gate, the supported-toolchain build and tests, `make
validate`, `make guidance-check`, and `git diff --check`. Record any
third-party toolchain incompatibility here instead of weakening concurrency
checks or adding broad `@preconcurrency` or `@unchecked Sendable` escapes.
