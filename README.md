<h1 align="center">
  <img src="docs/images/tu-app-icon.svg" width="96" alt="tu" />
  <br/>
  tu
</h1>

<p align="center">
  <strong>T</strong>oken <strong>U</strong>sage analytics for Claude Code, Codex, and OpenCode.<br/>
  Local-first, in your menu bar. No setup.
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

## Live status icon

The ring turns orange at 70% of your subscription cap and red at 90%. Tiles turn green while an agent CLI is running.

<table>
  <tr>
    <th align="center"></th>
    <th align="center">Normal</th>
    <th align="center">Warning &gt; 70%</th>
    <th align="center">Critical &gt; 90%</th>
  </tr>
  <tr>
    <th align="center">Idle</th>
    <td align="center"><img src="docs/images/tu-menubar-idle.svg" width="32" alt="Idle, normal" /></td>
    <td align="center"><img src="docs/images/tu-menubar-idle-warning.svg" width="32" alt="Idle, warning" /></td>
    <td align="center"><img src="docs/images/tu-menubar-idle-critical.svg" width="32" alt="Idle, critical" /></td>
  </tr>
  <tr>
    <th align="center">Active</th>
    <td align="center"><img src="docs/images/tu-menubar-active.svg" width="32" alt="Active, normal" /></td>
    <td align="center"><img src="docs/images/tu-menubar-active-warning.svg" width="32" alt="Active, warning" /></td>
    <td align="center"><img src="docs/images/tu-menubar-active-critical.svg" width="32" alt="Active, critical" /></td>
  </tr>
</table>

A glance tells you whether something is running and how close you are to your cap.

## Level badge

Every 100M tokens in the last 30 days unlocks the next level (floor semantics: 1.9B → Lv.19). Below 100M defaults to Lv.1. Levels decompose into tier glyphs large-to-small:

| Glyph | Worth |
| --- | --- |
| 👑 | 64 |
| ☀️ | 16 |
| 🌙 | 4 |
| ⭐ | 1 |

Examples:

| Tokens (30d) | Level | Renders |
| --- | --- | --- |
| 50M | Lv.1 | ⭐ |
| 400M | Lv.4 | 🌙 |
| 500M | Lv.5 | 🌙⭐ |
| 1.6B | Lv.16 | ☀️ |
| 1.9B | Lv.19 | ☀️⭐⭐⭐ |
| 6.4B | Lv.64 | 👑 |

The badge lives on the Activity tab, above the heatmap.

## Usage breakdown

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
      <p>Per-session cost and wall-clock duration. The receipt view your agent CLI never gave you.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="left" valign="middle">
      <h3>Model</h3>
      <p>Attribution by model with a donut chart and sortable table. Sort by cost, tokens, or request count.</p>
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
      <p>Your usage rendered as an ASCII receipt with totals, per-model tokens, and cost split for the active window. Export it as a themed PNG for sharing.</p>
    </td>
  </tr>
</table>

## Shareable receipts

The Receipt tab renders the active window as a printable receipt with totals, per-model token attribution, and cost split across input / output / cache. One click turns it into a themed PNG for sharing.

<table>
  <tr>
    <td width="33%" align="center">
      <a href="docs/images/receipts/classic.png"><img src="docs/images/receipts/classic.png" alt="Classic theme" /></a>
      <br/><sub><b>Classic</b></sub>
    </td>
    <td width="33%" align="center">
      <a href="docs/images/receipts/thermal.png"><img src="docs/images/receipts/thermal.png" alt="Thermal theme" /></a>
      <br/><sub><b>Thermal</b></sub>
    </td>
    <td width="33%" align="center">
      <a href="docs/images/receipts/trattoria.png"><img src="docs/images/receipts/trattoria.png" alt="Trattoria theme" /></a>
      <br/><sub><b>Trattoria</b></sub>
    </td>
  </tr>
  <tr>
    <td width="33%" align="center">
      <a href="docs/images/receipts/ledger.png"><img src="docs/images/receipts/ledger.png" alt="Ledger theme" /></a>
      <br/><sub><b>Ledger</b></sub>
    </td>
    <td width="33%" align="center">
      <a href="docs/images/receipts/cyber.png"><img src="docs/images/receipts/cyber.png" alt="Terminal theme" /></a>
      <br/><sub><b>Terminal</b></sub>
    </td>
    <td width="33%" align="center">
      <a href="docs/images/receipts/telegram.png"><img src="docs/images/receipts/telegram.png" alt="Telegram theme" /></a>
      <br/><sub><b>Telegram</b></sub>
    </td>
  </tr>
</table>

## Install

1. Download the right zip for your Mac from [Releases](https://github.com/chenjiandongx/tu/releases):
   - **Apple Silicon** (M1/M2/M3/...) → `tu-arm64-vX.Y.Z.zip`
   - **Intel** → `tu-x86_64-vX.Y.Z.zip`

2. Unzip and drag `tu.app` to `/Applications/`.

Requires macOS 14+.

## Zero config

Launch the app and you're done. No API keys, no sign-in. tu finds the agent CLIs you already have and reads their local logs. Pricing is bundled, and quota refresh reuses the credentials your CLI already stored.

## Privacy

Logs are read from disk and stay on your machine. Nothing is uploaded. The SQLite cache is derived from those logs and is safe to wipe anytime.

The only outbound call is quota refresh, which hits the provider's usage API with credentials your CLI already stored.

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
