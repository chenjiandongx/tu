# CLAUDE.md — tu

## Project Overview

tu is a macOS menu bar app that renders a GitHub-style contribution heatmap of token usage for AI coding agent CLIs (Claude Code, Codex, OpenCode). The app lives entirely in the menu bar (`LSUIElement = true`, no Dock icon).

**Stack:** Swift 6.1 · SwiftUI · SQLite (C API) · zero external dependencies
**Platform:** macOS 14 (Sonoma)+
**Testing:** Swift Testing framework (not XCTest)

## Build & Run

```bash
make build          # Release build → .build/release/tu.app
make install        # Build + copy to /Applications
make dev            # Debug build + run
make dev-reload     # Kill → install → open (rapid iteration)
swift test          # Run tests
swift build         # Debug build only
```

To verify UI changes: `make dev-reload`, then click the menu bar icon. For programmatic access: `osascript -e 'tell application "System Events" to tell process "tu" to perform action "AXPress" of menu bar item 1 of menu bar 2'`.

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│  MenuBarView (SwiftUI MenuBarExtra .window style)               │
│    ├─ Agent segmented picker + metric picker + refresh          │
│    ├─ Summary line (GitHub-style)                               │
│    ├─ HeatmapView (Canvas-based grid)                           │
│    └─ Day detail panel (tap-to-expand)                          │
├─────────────────────────────────────────────────────────────────┤
│  WallViewModel (@MainActor @Observable)                         │
│    Pipeline: providers → aggregator → cache → builder           │
├─────────────────────────────────────────────────────────────────┤
│  Services                                                        │
│    ├─ AgentProvider protocol — per-agent parsing strategy        │
│    │   ├─ ClaudeCodeProvider  ~/.claude/projects/**/*.jsonl      │
│    │   ├─ CodexProvider       ~/.codex/sessions/**/*.jsonl       │
│    │   └─ OpenCodeProvider    opencode.db (SQLite)               │
│    ├─ UsageAggregator — group messages into DailyUsage by date   │
│    ├─ CacheStore — SQLite cache, incremental scan via mtime      │
│    └─ WallDataBuilder — quantile level classification, streaks   │
├─────────────────────────────────────────────────────────────────┤
│  Models                                                          │
│    Agent · AgentFilter · Metric · AssistantMessage               │
│    DailyUsage · WallDay · UsageSummary · WallData                │
└─────────────────────────────────────────────────────────────────┘
```

**Data flow:**
```
Agent Providers → parseFiles() → [AssistantMessage]
  → UsageAggregator.aggregate() → [String: DailyUsage]
  → CacheStore.mergeDailyUsage() (SQLite upsert)
  → WallDataBuilder.build() → WallData
  → WallViewModel → MenuBarView
```

**Key design decisions:**
- `AgentProvider` is a value-type protocol (`Sendable`); adding a new agent requires only a new struct
- SQLite via raw C API — no ORM wrapper, no third-party dependencies
- Incremental file scanning via mtime comparison; full rescan if cached data is empty
- `WallDataBuilder` receives an optional `dateRange` to produce consistent heatmap width across agent filters

## Project Layout

```
Sources/tu/
├── App/TUApp.swift                  # @main entry point, MenuBarExtra
├── Models/                          # Data types (all value types, Codable where needed)
├── Services/
│   ├── AgentProvider.swift           # Protocol definition
│   ├── CacheStore.swift              # SQLite cache + scan log
│   ├── UsageAggregator.swift         # Message → DailyUsage grouping
│   ├── WallDataBuilder.swift         # DailyUsage → WallData (levels, streaks)
│   └── Providers/                    # One file per agent CLI
├── ViewModels/WallViewModel.swift    # @Observable pipeline orchestrator
└── Views/
    ├── MenuBarView.swift             # Main popover layout
    ├── HeatmapView.swift             # Canvas-rendered grid + tooltip
    └── WallColors.swift              # Color palette + number formatting

Tests/tuTests/                        # Swift Testing (import Testing, @Test)
.claude/
├── knowledge/                        # Token counting docs per agent
└── plans/                            # Implementation plan documents
```

## Swift & SwiftUI Best Practices

### Concurrency
- Use `@MainActor @Observable` for view models (modern Observation framework, not `ObservableObject`/`@Published`)
- Inject via `@Environment(ViewModel.self)` in views, not `@StateObject`/`@ObservedObject`
- Provider types must be `Sendable`; mark `@unchecked Sendable` only when manually synchronized (e.g. `CacheStore` with `DispatchQueue`)
- Use `async/await` and `TaskGroup` for concurrent file parsing; never dispatch queues for new code

### SwiftUI Views
- Use `Canvas` for high-frequency custom drawing (heatmap cells, month labels) — avoids per-cell View allocation overhead
- Prefer computed `var body` over nested `ViewBuilder` methods for simple view composition
- Use `.scrollClipDisabled()` when overlay content (tooltips) must extend beyond scroll bounds
- `GeometryReader` only when measuring dynamic sizes (tooltip width); avoid it for layout

### Models
- Prefer value types (`struct`/`enum`) over reference types (`class`)
- Models should be `Codable + Sendable + Equatable` by default; add `Identifiable` only when used in `ForEach`
- Keep models immutable; use `mutating func` or factory methods for transformations
- Use `enum` with associated values for closed taxonomies (e.g. `AgentFilter`, `Metric`)

### SQLite (C API)
- Bind all parameters via `sqlite3_bind_*`; never interpolate strings into SQL
- Use `SQLITE_TRANSIENT` for string/data blobs whose memory is not managed by the caller
- Wrap database access behind a serial `DispatchQueue` for thread safety
- Use prepared statements (`sqlite3_prepare_v2`) for repeated queries; finalize in `defer`

### Code Style
- **English only** — all code, comments, commit messages, plan documents, variable names, and UI strings must be in English. No exceptions.
- No external dependencies unless absolutely necessary — prefer system frameworks
- No comments unless the *why* is non-obvious (hidden constraint, subtle invariant, workaround)
- Use `enum` (no cases) as namespacing for pure static utility types (e.g. `WallColors`, `UsageAggregator`)
- File organization: one primary type per file, name matches type name
- Access control: default to `internal`; use `private` for implementation details, `public` only if needed for tests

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
