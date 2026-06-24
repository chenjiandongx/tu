<h1 align="center">
  <img src="docs/images/tu-app-icon.svg" width="96" alt="tu" />
  <br/>
  tu
</h1>

<p align="center">
  <strong>T</strong>oken <strong>U</strong>sage analytics for Claude Code, Codex, and OpenCode.<br/>
  Local-first. In your menu bar.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg" alt="Platform" />
  <img src="https://img.shields.io/badge/swift-6.1-orange.svg" alt="Swift" />
  <img src="https://img.shields.io/badge/dependencies-0-success.svg" alt="Dependencies" />
</p>

<p align="center">
  <a href="#install"><strong>Install →</strong></a>
  &nbsp;·&nbsp;
  <a href="#privacy">Privacy</a>
  &nbsp;·&nbsp;
  <a href="#supported-sources">Sources</a>
  &nbsp;·&nbsp;
  <a href="#development">Development</a>
</p>

<p align="center">
  <img src="docs/images/activity.png" width="480" alt="Activity tab" />
</p>

---

## A status icon that breathes

The menu bar item mirrors this design — a quota ring and 2×2 grid. Two states:


- <img src="docs/images/tu-menubar-idle.svg" width="24" alt="Idle" /> — idle, no agent running.
- <img src="docs/images/tu-menubar-active.svg" width="24" alt="Idle" />  — an agent CLI is actively writing tokens.

A glance at the menu bar tells you whether something is running.

---

## Tour

<table>
  <tr>
    <td width="50%" align="left" valign="middle">
      <h3>Project</h3>
      <p>Which repos are burning your budget. Sort by cost or share-of-spend; click any row to drill into its sessions.</p>
    </td>
    <td width="50%" align="center">
      <a href="docs/images/project.png"><img src="docs/images/project.png" width="400" alt="Project tab" /></a>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <a href="docs/images/session.png"><img src="docs/images/session.png" width="400" alt="Session drill-down" /></a>
    </td>
    <td width="50%" align="left" valign="middle">
      <h3>Session</h3>
      <p>Per-session cost and wall-clock duration — the receipt view your agent CLI never gave you.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="left" valign="middle">
      <h3>Model</h3>
      <p>Attribution by model — donut plus sortable table. See what's driving cost, tokens, or request count.</p>
    </td>
    <td width="50%" align="center">
      <a href="docs/images/model.png"><img src="docs/images/model.png" width="400" alt="Model tab" /></a>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <a href="docs/images/receipt.png"><img src="docs/images/receipt.png" width="400" alt="Receipt tab" /></a>
    </td>
    <td width="50%" align="left" valign="middle">
      <h3>Receipt</h3>
      <p>Every session, itemized. Filter by agent, model, or window; totals update live as you narrow the scope.</p>
    </td>
  </tr>
</table>

---

## Install

1. Download the right zip for your Mac from [Releases](https://github.com/chenjiandongx/tu/releases):
   - **Apple Silicon** (M1/M2/M3/...) → `tu-arm64-vX.Y.Z.zip`
   - **Intel** → `tu-x86_64-vX.Y.Z.zip`

   Not sure which? Run `uname -m` in Terminal — it prints `arm64` or `x86_64`.

2. Unzip and drag `tu.app` to `/Applications/`.

3. First launch, pick one (one-time — macOS Gatekeeper, since the app is ad-hoc signed):
   - Control-click `tu.app` in Finder → *Open* → *Open*, **or**
   - Terminal: `xattr -dr com.apple.quarantine /Applications/tu.app`

Requires macOS 14+.

## Privacy

Local-first by design — no server, no log uploads, no account. Logs are read from disk and stay on your machine. The SQLite cache at `~/Library/Application Support/tu/cache.db` is fully rebuildable from source; settings live alongside in `settings.json`. Pricing is bundled; quota refresh reads local CLI credentials on demand and calls the provider usage API, degrading gracefully on failure.

## Supported sources

| Source | Local data read |
| --- | --- |
| Claude Code | `~/.claude/projects/**/*.jsonl` |
| Codex | `~/.codex/sessions/**/*.jsonl`, `~/.codex/archived_sessions/**/*.jsonl`, `~/.codex/session_index.jsonl` |
| OpenCode | `opencode.db` under `XDG_DATA_HOME`, `OPENCODE_DATA_DIR`, or `~/.local/share/opencode` |

## Development

From source:

```bash
git clone https://github.com/chenjiandongx/tu.git
cd tu
make install        # build + copy to /Applications
```

Or for day-to-day work:

```bash
make build      # release build (host arch)
make dev        # debug + run
make reload     # kill → rebuild → install → relaunch
make check      # pre-push gate: lint --strict + tests + build
```

`make help` lists all targets. Requires Xcode CLI tools, Swift 6.1+, SwiftLint.

## License

MIT. See [LICENSE](LICENSE).
