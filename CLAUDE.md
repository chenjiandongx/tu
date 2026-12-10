# CLAUDE.md - tu

## Project Overview

tu is a macOS menu bar app that surfaces token usage analytics for AI coding agent CLIs (Claude Code, Codex, OpenCode, Kimi Code, ZCode, DSH, Antigravity CLI and Desktop under AGY). The popover offers a GitHub-style contribution heatmap, hourly histogram, level badge, and per-project / per-model breakdowns, sliceable by tokens / requests / cost across arbitrary date ranges. Menu bar only (`LSUIElement = true`, no Dock icon).

**Stack:** Swift 6.1 · SwiftUI · SQLite (C API) · zstd (official SwiftPM source package)
**Platform:** macOS 14 (Sonoma)+
**Testing:** Swift Testing framework (not XCTest)

## Build & Run

```bash
# Build
make build          # Release build → .build/release/tu.app
make install        # Build + copy to /Applications
make dev            # Debug build + run
make reload         # Kill → rebuild → install → relaunch
make clean          # Remove build artifacts

# Test & Lint
make test           # Run tests
make check          # Pre-push gate: swiftlint --strict + tests + build
make lint           # Auto-fix style violations in place (run before check)

# Operations
make screenshot     # Open popover + capture screenshot to /tmp
make status         # Check if app is running
make kill           # Kill running app
make restart        # Restart the app
```

## Project Constraints

- **English only** for all code, comments, commit messages, variable names, and UI strings
- Minimize external dependencies; only add one when the benefit clearly outweighs the maintenance cost
- Keep zstd pinned to an exact version and commit `Package.resolved`; include its BSD license in application bundles
- Instructions in this file take precedence over any skill or agent workflow. When a skill's instructions conflict, follow this file
- Cache DB is fully rebuildable from source files; schema changes go directly in `createSchema()` without migration
- Comments explain **why**, not **what**: drop inline WHAT-comments that restate the line below (e.g. `// Clamp x to stay within width`), keep rationale for non-obvious decisions (magic-number anchors, by-design defaults, domain filters, invariant guards, dedup precedence). `// MARK: -` is allowed as a structured Xcode jump-bar anchor, not a prose banner.
- **Comments state invariants, not rot-prone pointers**: avoid LOC counts, `File:line` refs, and cross-file/cross-test pointers. These decay on unrelated edits. External upstream refs (vendored paths, RFCs) are fine.
- **Tests exercise real types, not stubs**: drive `AgentProvider` / `CacheStore` with JSONL fixtures and raw SQL rows on `:memory:`. Stubs short-circuit the parser and silently hide regressions. Mocks are acceptable for orchestration concerns (reentrancy guards, parallel dispatch, error mapping, incremental-vs-full routing) where the parsing logic itself is covered by real-fixture tests; HTTP-level stubbing via `MockURLProtocol` for network clients is also fine.
- **Pricing tests cover rules, not model lists**: ordinary model/alias additions update configuration only; generic rule tests and bundled configuration validation cover them automatically. Add targeted tests when resolution behavior, token semantics, or upstream log formats change. Check alias target semantics against authoritative sources during review; structural validation cannot prove a model mapping is correct.
- **Never write to the auto-memory system** (`~/.claude/.../memory/`). Memories go stale quickly and carry implicit context that misleads future sessions. Surface context through CLAUDE.md, plan files, or commit messages instead — all reviewable in the repo.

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

Format:
```
<type>[optional scope]: <description>

[optional body — see below]

[optional footer(s)]
```

Every commit must include a `Co-Authored-By:` trailer — no exceptions, even for chore/docs/revert commits.

Body guidance:
- **Optional.** If the subject line tells the whole story, omit the body entirely.
- Treat the body as a **supplement** to the subject — high-signal context a reviewer needs *before* reading the diff (motivation, issue link, surprising constraint). Not a place to discuss design rationale or walk through the implementation.
- **Skip** reproduce steps, verification logs, before/after state reports, and restatements of what the diff already shows.

## Plan Execution Rules

### 1. Planning

Write plans to `.claude/plans/` as markdown files **before writing any code**. Do not begin implementation until the plan file exists. File name format: `$date-$name.md` (e.g. `2026-06-08-makefile-overhaul.md`). Plans are local-only and never committed.

```markdown
# Plan: <short title>

> Status: [x]

## Context
Why this change is needed, the problem, motivation, or intended outcome.

## Phase N: <phase title>

> Status: [x]

**Files:** `path/to/FileA.swift`, `path/to/FileB.swift`
**Goal:** one sentence describing the verifiable outcome
**Validation:** `make check` / manual check

### Changes
- Add `TypeName` with properties X, Y, Z
- Modify `func foo()` to handle case N
- Wire `ViewA` to `ViewModelB` via `.onAppear`

## Phase N+1: ...
```

Rules:
- Plans must have at least 3 phases. Add more when the task warrants finer granularity.
- Break work into phases where each phase produces a self-contained, testable increment.
- Every phase must list **concrete file paths** and a **validation method** (`make check`, `make reload`, or manual check).
- Scope phases to minimize rollback cost. Prefer small verified steps over large batch changes.
- Each plan and phase has a `Status: [x]` / `Status: [√]` marker.

### 2. Execution

Execute plans using `/goal` mode. Before making any changes, create a new branch from main (e.g. `feat/short-name` or `fix/short-name`). Once execution starts, do not stop until all phases are complete. If you encounter a blocker, resolve it and continue without handing it back to the user unfinished.

For each phase, execute all four steps **before moving to the next phase**:

1. **Implement** the changes described in the phase.
2. **Verify** the phase goal is met:
   - All changes: run `make lint` first (applies auto-fixes in place), then `make check` (the actual gate). Both must pass.
   - UI changes: additionally run `make reload`, wait 5s for data to load, then `make screenshot` and inspect `/tmp/tu-screenshot.png` via the Read tool.
   - If any step fails, fix before proceeding to the next phase.
3. **Commit** with a message following the Commit Conventions format. Do not batch multiple phases into one commit.
4. **Mark the phase done** by flipping its `Status: [x]` → `[√]` in the plan file. Do not start the next phase until the marker is updated.

### 3. Post-Plan

After all phases are complete:

1. **Verify** with a final `make check` (the gate from Execution step 2).
2. **Review** all changes with at least two passes. First pass: run `/code-review` for bugs, logic errors, and correctness. Second pass: run `/simplify` for project conventions, code style, and simplicity.
3. **Summarize** by reviewing all commits end-to-end (`git log` + `git diff --stat`) and output what was built, key decisions, files modified with lines added/deleted, and suggested next steps.
4. **Close** by updating the plan-level status to `[√]`.
5. **Merge**: ask the user whether to merge the branch back to main. If yes, rebase onto main, then fast-forward merge.
