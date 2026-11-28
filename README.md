# ⚡ PacLife

> **All Eyez on your environment.**

A persistent **Power Platform CLI (`pac`) statusline** above every prompt in your terminal
(or [fixed at the top](#inline-pane-or-pinned), if you prefer).
Always know **who** you're logged in as, **which tenant**, **which environment**, and **which solution**
you're working on — before you run that `pac solution import` against the wrong org.

![PacLife statusline pinned to the top of the terminal](paclife-banner.png)

## How it started

A colleague started living in the Power Platform CLI and kept hitting the same
wall before every command: *which environment am I actually pointed at right
now?* The honest way to find out is `pac org who` — six seconds, one network
round-trip, and a small prayer that the answer isn't "Production." He wanted that
answer **pinned to the top of his terminal**: always on, no round-trip, no
praying.

> "Can't you just... make that?"

Reader, this is *"just make that."*

The name wrote itself. `pac` + a statusline keeping **All Eyez on your
environment** left no responsible alternative to naming it after 2Pac's *Pac's
Life*. Yes, really. Roll the tape:

[![2Pac — Pac's Life](https://img.youtube.com/vi/iIlUNd7suew/hqdefault.jpg)](https://www.youtube.com/watch?v=iIlUNd7suew)

## Why

- `pac org who` takes **6+ seconds** (network round-trip). PacLife reads pac's **local auth store**
  and renders in **milliseconds** — no network calls, ever.
- The statusline **refreshes after every command**: run `pac auth select` or `pac env select`
  and the next prompt shows the new context.
- **Production gets the red treatment**: environments of type `Production`/`Default` — or any URL
  you mark as protected — show a red segment stating why: `⚠ Production`, `⚠ Default Environment`
  or `⚠ Protected`.
- **Service principals are unmistakable**: SPN auth renders on a purple segment with the AppId,
  so a CI/consultant identity is never mistaken for you.
- **Sovereign clouds stand out**: GCC / GCC High / DoD / China get a high-visibility magenta segment.

## Install

```powershell
irm https://raw.githubusercontent.com/Gakinchi/paclife/main/install.ps1 | iex
```

Installs the latest [GitHub Release](https://github.com/Gakinchi/paclife/releases)
into your user module path and adds an activation block to your PowerShell profile.

**Requirements:** a VT-capable terminal (Windows Terminal, VS Code terminal, iTerm2, ...).
Works on both PowerShell 7+ and Windows PowerShell 5.1 — it's the terminal that matters, not the shell.
In a legacy console without VT support, PacLife simply stays quiet.

## Commands

| You type | Which is | What it does |
|---|---|---|
| `paclife` | `Show-PacLife` | print the compact context line once |
| `alleyez` | `Show-PacLife -Full` | *All Eyez on Me* — the full detail banner |
| `keepyaheadup` | `Enable-PacLife` | turn the statusline on (+ profile) |
| `lifegoeson` | `Disable-PacLife` | turn it off and restore the terminal |
| `changes` | `Update-PacLife` | update to the latest release |
| | `Get-PacContext` | the context as an object, for your own scripts |
| | `Get-PacLifeStatusLine` | the context as one line, for an AI agent's statusline ([see below](#inside-an-ai-coding-agent-claude-code-copilot-cli-cursor)) |

## What the statusline shows

| Segment | Source |
|---|---|
| Identity | user UPN (blue) or service principal AppId (purple, `SPN`) |
| Environment | friendly name, colored **red** (Production/Default/protected), **green** (Sandbox/Developer/Trial), **yellow** (unknown or *no environment selected*) |
| Auth kind | only shown for legacy `DATAVERSE`/`ADMIN` profiles (explains why some pac commands fail despite being "logged in") — the modern `UNIVERSAL` default is hidden |
| Geo / cloud | the environment's region (`EMEA`, dim); the cloud appears only when sovereign (`GCC High`, magenta) — the default `Public` cloud is hidden |
| Solution | detected from your working directory (`.cdsproj`, `src/Other/Solution.xml`, `.pcfproj` — searched upward, like git finds `.git`), with its version: `sln ContosoCore 1.2.0.3` |
| Profiles | `4 profiles` — shown when you have more than one to switch between (`pac auth list`; details in `alleyez`) |
| pac version | the locally installed CLI version |

The terminal **tab title** is set to the environment name too, so you can tell your tabs apart.

## Inline, pane or pinned

PacLife can draw the statusline in three ways. Set `"mode"` in `~/.paclife.json`:

| | `"inline"` (default) | `"pane"` | `"pinned"` |
|---|---|---|---|
| Where | its own line above every prompt | its own pane at the top of the tab, always in view | the top row of the terminal, always in view |
| Scrollback | **works as normal** | **works as normal** | **lost**: output that scrolls off the screen is gone |
| Works in | any VT terminal | Windows Terminal only | any VT terminal |
| Screen cost | one line per prompt | about four rows, once | one row |
| Full-screen apps (vim, less) | unaffected | unaffected | top row is disturbed until the next prompt |

**Pane** is the mode for "always at the top, and I still want to scroll back". PacLife
splits the tab and runs the statusline in a small pane above your shell, so the shell
stays an ordinary terminal. Things to know:

- Windows Terminal decides how small a pane may be (about three rows, depending on font
  and display scaling) and silently refuses anything smaller. PacLife finds the smallest
  height it accepts on the first start, which takes a few seconds once, and remembers it.
- Outside Windows Terminal, and in the VS Code terminal, pane mode falls back to inline.
- Every shell gets its own pane, so a tab you split yourself shows one statusline per shell.
- If you close the pane yourself, run `lifegoeson -Session` and `keepyaheadup -Session`
  to get it back.

Why pinned costs scrollback: the only way to keep a row fixed is a terminal *scroll
region* covering rows 2 to the bottom. Terminals (Windows Terminal, xterm, iTerm2, ...)
only save lines to scrollback when they scroll off the top of the *screen*. Lines that
scroll off the top of a region that starts on row 2 are discarded. So after an `ls` longer
than the window there is nothing to scroll back to. That is how terminals work, not
something PacLife can patch around, which is why inline is the default and pane mode
uses a separate pane instead of a scroll region.

Pick pinned when you want the context in view at all times in a terminal without
panes, and can live without scrolling back.

A change of mode takes effect on the next prompt.

## Matches your oh-my-posh theme

If you use [oh-my-posh](https://ohmyposh.dev), PacLife reads your active theme
(via `POSH_THEME`, offline — it never runs `oh-my-posh.exe`) and restyles itself to match:

- **Colors**: segments adopt your theme's palette, rendered in exact 24-bit truecolor.
- **Shape**: diamond-style themes (like *atomic*) get diamond-capped segments;
  powerline themes get their own separator glyph.
- **Semantics stay sacred**: the environment segment keeps its red/green/yellow meaning,
  but uses *your theme's own* red/green/yellow shades (with built-in fallback when the
  theme has no matching hue). Theme matching changes nuances, never meaning.

JSON themes only — YAML/TOML themes silently fall back to the built-in palette.
Set `"theme": "builtin"` to opt out.

## Configuration (`~/.paclife.json`, optional)

```json
{
  "protectedUrls": ["*contoso-prod*", "*.crm4.dynamics.com/"],
  "safeUrls": ["*playground*"],
  "windowTitle": true,
  "mode": "inline",
  "theme": "auto",
  "style": "auto"
}
```

- `protectedUrls` — wildcard patterns that force the red treatment regardless of environment type
  (for that production org someone created as a *Sandbox*...). `safeUrls` mutes it.
- `mode` — `"inline"` (a line above every prompt), `"pane"` (its own Windows Terminal pane
  on top) or `"pinned"` (top row, no scrollback). See [Inline, pane or pinned](#inline-pane-or-pinned).
- `theme` — `"auto"` (match oh-my-posh when present), `"builtin"`, or a path to an `.omp.json` file.
- `style` — `"auto"` (follow the theme), `"powerline"`, `"diamond"`, or `"plain"`.
- `NO_COLOR` environment variable is honored.

## Honesty notes (by design)

- PacLife shows the **last known context** — a mirror of what pac last wrote to disk.
  It never claims live status and never makes a network call (only `changes`/`install.ps1` touch
  the network, because you asked them to).
- The *"context last refreshed ≈ ..."* line in `alleyez` is derived from the cached token timestamp.
  An old date does **not** mean you must re-authenticate — pac renews tokens silently.
- **Logged in ≠ connected to an environment.** If you're authenticated without an environment,
  PacLife says so on a yellow segment instead of pretending.

## Using oh-my-posh or starship?

No problem — PacLife *wraps* your prompt function and calls it through, so both render.
Just make sure the PacLife block stays **last** in your `$PROFILE` (the installer puts it there).

## Inside an AI coding agent (Claude Code, Copilot CLI, Cursor)

PacLife draws on every PowerShell prompt. A full-screen TUI agent — **Claude Code CLI**,
**GitHub Copilot CLI**, **Cursor CLI** — takes over the whole screen and stops the prompt
loop, so the statusline is out of sight for the length of the session (and in pinned mode
the agent also resets the scroll region that held the top row). Two programs can't own
the same surface; this is structural, not a bug.

The fix is to **ride the agent's own statusline** instead.
All three agents support a custom statusline: they run a command and render its stdout at
the bottom of their UI. `Get-PacLifeStatusLine` is exactly that command's payload — the
same compact, theme-aware line, on one row. It reads pac's auth store directly, so it
needs nothing from the agent.

A ready-made launcher lives at [`agents/paclife-statusline.ps1`](agents/paclife-statusline.ps1)
(it discards the session JSON the agent pipes in and prints the line).

### Claude Code

Claude Code renders multiple lines, so the cleanest setup is to **compose** PacLife as a
second line under whatever your statusline already shows. If you already have a
`statusLine` script, append:

```powershell
Import-Module PacLife -ErrorAction SilentlyContinue
if (Get-Command Get-PacLifeStatusLine -ErrorAction SilentlyContinue) {
    "`n" + (Get-PacLifeStatusLine)
}
```

If you have no statusline yet, point `~/.claude/settings.json` straight at the launcher:

```json
{
  "statusLine": {
    "type": "command",
    "command": "powershell -NoProfile -File C:/Users/you/.claude/paclife-statusline.ps1"
  }
}
```

(or run `/statusline` in Claude Code and describe what you want).

### GitHub Copilot CLI

Custom statuslines are behind the `experimental` flag. Add to `~/.copilot/settings.json`:

```json
{
  "experimental": true,
  "statusLine": {
    "type": "command",
    "command": "powershell -NoProfile -File C:/Users/you/.copilot/paclife-statusline.ps1"
  }
}
```

Then, inside Copilot CLI, run `/statusline`, toggle **custom** on, and `/restart`.

### Cursor CLI

Cursor's custom-command statusline is experimental and its config schema isn't officially
documented yet, so the reliable path is the in-CLI helper: run **`/statusline`** in Cursor
and point it at the launcher, e.g.
`powershell -NoProfile -File C:/Users/you/.cursor/paclife-statusline.ps1`.

> **Heads-up:** Each agent spawns a fresh PowerShell per refresh, so the line adds a small
> `Import-Module` cost. PacLife's reads are mtime-cached and never hit the network, so it
> stays well within a statusline budget.

## Uninstall

```powershell
lifegoeson    # turn off + remove from profile
# or remove everything:
irm https://raw.githubusercontent.com/Gakinchi/paclife/main/uninstall.ps1 | iex
```

## FAQ

**Why doesn't it show whether my token is still valid?**
Because it can't know without a network call, and a statusline that makes network calls on every
prompt is a statusline you'll uninstall by lunch. See *Honesty notes*.

**I can't scroll back up after a long command.**
You are in pinned mode. Change `"mode"` in `~/.paclife.json` to `"pane"` or `"inline"`
and scrollback returns on the next prompt. See [Inline, pane or pinned](#inline-pane-or-pinned).

**The top row got messed up by a full-screen app (vim, less).**
Pinned mode only. It heals on your next prompt — the scroll region and statusline are
re-asserted every time.

**Does it send telemetry?**
No.

## License

MIT — see [LICENSE](LICENSE).
