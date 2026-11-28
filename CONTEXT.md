# PacLife — domain glossary

PacLife is a persistent Power Platform CLI statusline for the terminal, named after 2Pac's *Pac's Life*.

- **Last known context** — the snapshot `pac` last wrote to its local auth store
  (`authprofiles_v2.json`). PacLife is a *mirror* of this store: it never claims live
  status and never makes network calls.
- **Context freshness** — derived from the active profile's `ExpiresOn`
  (≈ the last time pac performed an authenticated call). Informational only;
  never worded as a token or authentication warning. An "expired" `ExpiresOn` does
  **not** mean re-auth is required — MSAL refresh tokens renew silently.
- **Logged in ≠ connected to an environment** — an auth profile may exist without an
  environment (`Resource` missing or non-Dataverse). Two distinct states, never
  conflated. No-environment is an explicit yellow state ("run `pac env select`").
- **Protected environment** — an environment that gets the red treatment.
  Default rule: `EnvironmentType` ∈ {Production, Default} → protected;
  {Sandbox, Developer, Trial} → safe; anything else → unknown (yellow).
  `protectedUrls` wildcard patterns in `~/.paclife.json` override the type
  (covers real production mislabeled as Sandbox); `safeUrls` patterns mute it.
  The displayed warning states the *cause* in plain words, natural casing —
  `⚠ Production`, `⚠ Default Environment`, or `⚠ Protected` (URL rule) —
  never slogans or vocabulary the user has to learn first.
- **Statusline** — the one-line context display the prompt hook draws on every prompt.
  It has three **modes**:
  - **Inline** (default) — the statusline is the first line of the prompt itself:
    ordinary output that scrolls into scrollback like everything else.
  - **Pane** — the statusline lives in its own Windows Terminal pane above the shell.
    Always in view *and* scrollback intact, because the shell's own surface is never
    touched. Windows Terminal only; elsewhere it falls back to inline. The **shell**
    is the PowerShell session the user types in; the **statusline pane** is the
    separate process that draws. They share one small state file: the shell writes its
    working directory there, and the pane lives as long as that file and the shell do.
  - **Pinned** — the statusline owns the top row of the terminal, held in place by a
    scroll region (rows 2..bottom). Always in view, but the terminal discards lines
    that scroll out of such a region, so **pinned mode has no scrollback**. Opt-in
    (`"mode": "pinned"`) for exactly that reason: a default must not take scrollback away.
- **Banner** — the on-demand detailed box rendered by `Show-PacLife -Full` (`alleyez`).
- **Identity** — who pac runs as: a *user* (UPN) or a *service principal*
  (AppId, client secret/cert auth). Service principals are visually unmistakable
  in the statusline so no one mistakes a CI/consultant identity for themselves.
- **Auth kind** — the profile's `Kind` (UNIVERSAL / DATAVERSE / ADMIN). Explains why
  some pac commands fail despite being "logged in". Shown in the statusline only when
  it is *not* UNIVERSAL (exception-based display: the modern default carries no
  information — same principle as the Public cloud being hidden entirely while
  sovereign clouds are highlighted). Always visible in the full banner.
- **Theme matching** — PacLife may adopt the shades and segment shapes of the user's
  oh-my-posh theme so the statusline looks native next to their prompt. The semantic
  colors are inviolable: theme matching changes *nuances* (the theme's own red/green/
  yellow), never *meaning* (red = protected, green = safe, yellow = unknown/missing).
