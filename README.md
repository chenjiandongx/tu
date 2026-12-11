<h1 align="center">
  <img src="docs/images/tu-app-icon.svg" width="96" alt="tu" />
  <br/>
  tu
</h1>

<p align="center">
  <strong>T</strong>oken <strong>U</strong>sage analytics for Claude Code, Codex, OpenCode, Kimi Code, ZCode, DSH, and AGY.<br/>
  Local-first, in your menu bar. No setup.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg" alt="Platform" />
  <img src="https://img.shields.io/badge/swift-6.1-orange.svg" alt="Swift" />
  <img src="https://img.shields.io/badge/source_dependencies-1-blue.svg" alt="Source dependencies: 1" />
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
      <p>Per-session cost and wall-clock duration, with drill-down into each project's sessions.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" align="left" valign="middle">
      <h3>Model</h3>
      <p>Daily trends by model, with a usage table showing cost, cache hit rate, and token counts.</p>
    </td>
    <td width="50%" align="center">
      <a href="docs/images/model.png"><img src="docs/images/model.png" width="400" alt="Model tab" /></a>
    </td>
  </tr>
</table>

## Install

1. Download the right zip for your Mac from [Releases](https://github.com/chenjiandongx/tu/releases):
   - **Apple Silicon** (M1/M2/M3/...) → `tu-arm64-YYYYMMDD-xxxxxxxx.zip`
   - **Intel** → `tu-x86_64-YYYYMMDD-xxxxxxxx.zip`

2. Unzip and drag `tu.app` to `/Applications/`.

Requires macOS 14+.

If no packaged download is available, follow the [source build instructions](#development).

Current builds use an ad hoc signature and are not notarized by Apple. If macOS
blocks a downloaded app you trust, follow Apple's
[instructions for opening unnotarized apps](https://support.apple.com/en-us/102445).

## Zero config

tu finds supported agents' local logs without a separate tu account or credential
entry. Usage statistics work from those logs. Pricing is bundled, and subscription
quota is available when tu can reuse your existing provider credentials.

## Privacy

Session logs are processed locally. tu's quota and pricing requests do not include
log contents, project paths, or session titles.

**Quota refresh** runs at startup and when the app refreshes, including manual
refresh. Credential sources are listed in priority order:

| Provider | Local credential sources | Request destination |
| --- | --- | --- |
| Claude Code | 1. Keychain entry `Claude Code-credentials`<br>2. `~/.claude/.credentials.json` | `api.anthropic.com` |
| ChatGPT (Codex) | 1. `~/.codex/auth.json` with a ChatGPT login | `chatgpt.com` |
| GLM | 1. OpenCode `auth.json` entry `zai-coding-plan`<br>2. `ZHIPU_API_KEY` / `ZAI_API_KEY` | `api.z.ai`, with fallback to `open.bigmodel.cn` |
| Kimi | 1. OpenCode `auth.json` entry `kimi-for-coding`<br>2. `~/.claude/settings.json`<br>3. `MOONSHOT_API_KEY` / `KIMI_API_KEY` | `api.kimi.com` |
| MiniMax | 1. `MINIMAX_API_KEY` | `api.minimaxi.com` |
| OpenCode Go | 1. OpenCode `auth.json` entry `opencode`<br>2. `~/.claude/settings.json`<br>3. `OPENCODE_API_KEY` | `opencode.ai` |
| AGY | 1. The AGY CLI's saved login | Delegated to `agy usage --json` for Gemini quota |

Environment variables must be available to the tu process. When `XDG_DATA_HOME`
is set, tu uses `$XDG_DATA_HOME/opencode/auth.json`. Otherwise, it checks:

1. `~/Library/Application Support/opencode/auth.json`
2. `~/.local/share/opencode/auth.json`

Claude Code Keychain access may prompt for permission. AGY may use a login shell
to locate its CLI; the CLI handles its own login and token refresh.

**Price refresh:** Clicking **Settings → Pricing → Refresh Now** fetches the
model catalog from `https://openrouter.ai/api/v1/models` without credentials.

The local SQLite cache at `~/Library/Application Support/tu/cache.db` contains
usage metrics, project paths, session IDs, and titles. Clearing it, or upgrading
to a different cache schema, rebuilds only the source data still on disk.
ZCode retains source usage for 30 days, so older ZCode history held only in tu's
cache is lost when the cache is rebuilt.

## Supported sources

| Source | Local data read |
| --- | --- |
| Claude Code | `~/.claude/projects/**/*.jsonl` |
| Codex | `~/.codex/sessions/**/*.jsonl`, `~/.codex/archived_sessions/**/*.jsonl`, `~/.codex/session_index.jsonl` |
| OpenCode | `opencode.db` under `XDG_DATA_HOME`, `OPENCODE_DATA_DIR`, or `~/.local/share/opencode` |
| Kimi Code | `~/.kimi-code/sessions/wd_*/session_*/agents/*/wire.jsonl` |
| ZCode | `~/.zcode/cli/db/db.sqlite` (including its WAL) |
| DSH | `~/.dsh/sessions/*/session-*/session.v4.jsonl(.zstd)` |
| AGY (CLI & Desktop) | `transcript.jsonl` under `~/.gemini/antigravity-cli/brain/*/.system_generated/logs/` and `~/.gemini/antigravity/brain/*/.system_generated/logs/`; `conversation_summaries.db` in each source directory |

Antigravity CLI and Desktop usage appears together under AGY. Each source is read independently;
imported conversation history is not deduplicated across different conversation IDs.
The menu bar icon checks for recent session-log writes every 15 seconds and stays green
while a monitored source has written within the last 30 seconds. A running task that does
not write logs for longer than that window can appear idle.

Pricing follows exact catalog IDs, explicit spelling aliases, configured family variants,
and unambiguous vendor-prefix elision, in that order. `PricingVariants.json` defines
family-wide effort suffixes, so new Gemini base models automatically price their
low/medium/high/xhigh variants when the catalog is refreshed. Service tiers such as
`:batch` remain separate, and unrelated suffixes are not guessed.

Saved or refreshed prices override bundled model groups; bundled-only models remain
available when a local catalog is older or incomplete. Conflicting candidates remain
unpriced. Costs are catalog estimates. Raw cached model IDs determine costs before
statistics are merged into their existing normalized display groups; no cache reset
is needed for new mappings.

## Development

From source:

```bash
git clone https://github.com/chenjiandongx/tu.git
cd tu
make install        # build + replace tu.app in /Applications
```

Or for day-to-day work:

```bash
make build      # release build (host arch)
make dev        # debug + run
make reload     # kill → rebuild → install → relaunch
make check      # pre-push gate: lint --strict + tests + build
```

`make help` lists all targets. Requires Xcode CLI tools, Swift 6.1+, SwiftLint.

SwiftPM downloads the official [zstd](https://github.com/facebook/zstd) source
package on the first build. Version 1.5.7 is pinned in `Package.swift`, and
`Package.resolved` records the exact revision. The library is linked into the
app; users of the packaged app do not need to install zstd separately.

## License

tu's original code is MIT licensed. See [LICENSE](LICENSE) and
[third-party notices](THIRD_PARTY_NOTICES.md) for the zstd BSD license included
in application bundles.
