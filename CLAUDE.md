# CLAUDE.md — tu

## Project Overview

tu is a macOS menu bar app that renders a GitHub-style contribution heatmap of token usage for AI coding agent CLIs (Claude Code, Codex, OpenCode). Menu bar only (`LSUIElement = true`, no Dock icon).

**Stack:** Swift 6.1 · SwiftUI · SQLite (C API) · zero external dependencies
**Platform:** macOS 14 (Sonoma)+
**Testing:** Swift Testing framework (not XCTest)

## Build & Run

```bash
make build          # Release build → .build/release/tu.app
make install        # Build + copy to /Applications
make dev            # Debug build + run
make dev-reload     # Kill → install → open (rapid iteration)
make test           # Run tests
make clean          # Clean build artifacts
```

For programmatic access: `osascript -e 'tell application "System Events" to tell process "tu" to perform action "AXPress" of menu bar item 1 of menu bar 2'`.

## Code Style

- **English only** — all code, comments, commit messages, variable names, and UI strings
- No external dependencies — prefer system frameworks
- No comments unless the *why* is non-obvious
- File organization: one primary type per file, name matches type name

## Commit Conventions

All commits must use `Conventional Commits` prefixes. Select the type based on the actual change scope:

| Type       | When to use                                    |
| ---------- | ---------------------------------------------- |
| `feat`     | New user-facing feature or capability          |
| `fix`      | Bug fix or correctness correction              |
| `docs`     | Documentation-only changes                     |
| `style`    | Formatting, whitespace, or CSS (no logic)      |
| `refactor` | Code restructure with no feature/behavior change |
| `perf`     | Performance improvement                        |
| `test`     | Add or update tests                            |
| `build`    | Build system or dependency changes             |
| `ci`       | CI/CD pipeline or config changes               |
| `chore`    | Maintenance, tooling, or miscellaneous         |
| `revert`   | Revert a previous commit                       |

Format: `<type>: <imperative summary>` — e.g. `feat: add special config filter to agent details`.

PR titles must follow the same `<type>: <summary>` format.

## Plan Execution Rules

### Planning
1. Break every plan into **at least 4 phases**. Each phase must have a verifiable goal, specific files, and a validation method.
2. Write plans to `.claude/plans/` as markdown files.

### Execution
3. Complete all phases in one session without pausing between phases.
4. After each phase: code review → `swift test` → `make build` → commit.
5. For UI changes: `make dev-reload` → visual verification → report findings.

### Post-Plan
6. Update plan document to reflect actual changes. Mark phases complete.
7. Final cross-file code review. Commit updated plan.
