# XpieUI: Edit Mode

Retail WoW addon (12.1.x) that enhances Blizzard's own Edit Mode: pixel-exact X/Y, nudge, center, strata and
frame level on every Edit Mode frame, chat button toggles and unclamping, and wider size ranges. Xpie's
personal addon, maybe published later. Requires XpieUI: Core.

- **Start here:** `docs/DESIGN.md` (what and why, Xpie's decisions in §7), `docs/HANDOFF.md` (how: layout,
  build order, saved data, tests), `docs/DEV.md` (what Blizzard's 12.1.7 source says: dialog, save path,
  units, chat, taint). Settled decisions are Xpie's: don't reopen them without asking.

## Rules

- **Edit Mode stays in charge (beside, not over).** Only frames Blizzard's Edit Mode already moves. No new
  frames registered with Edit Mode. Positions go through Edit Mode's own change-and-save path and live in the
  player's layouts. Never keep a parallel position store. Our rows are added to Edit Mode's own settings dialog,
  built from its controls.
- **Taint first.** Edit Mode moves protected frames (action bars, unit frames). Prefer `hooksecurefunc` and our
  own child frames. Never replace Blizzard methods, never write fields onto Blizzard's tables or system frames,
  never call Blizzard mixin methods from our code paths unless `docs/DEV.md` shows it's safe. Test changes with
  `/console taintLog 1`. If rows can't go into the dialog without taint, **stop and ask Xpie** (HANDOFF §7).
- **Combat:** strata, level and position changes on protected frames go through `XpieUI:RunOutOfCombat(fn, tag)`
  (Core's `Keys` lib, so add `Keys = 1` to Core.lua's `libs`). Tag per system so only the newest change applies.
  The row says "Applies after combat".
- **It looks like Blizzard made it.** No third-party libraries, no packaged fonts, Blizzard art, templates and
  font objects. Settings live only in Options > AddOns under **XpieUI** (Core's `Settings` lib) and inside Edit
  Mode's own dialog.
- **No XpieUI in the game itself.** Outside the AddOns list and Options > AddOns, no player-visible text names
  XpieUI or this addon, and there are no "click to…" hints. Word every label, tooltip and message as Blizzard
  would for a native Edit Mode setting (for example, the X/Y tooltip: "Screen pixels from the frame's anchor").
  Tell the player things through Core's `Notify`. `EM:Print` is for slash replies and debug only. Install
  problems go through `XpieUI.Warn` (debug only).
- **Verify against the source, not memory.** Check Blizzard's UI in `references/wow-ui-source` (a gitignored
  sparse clone of Gethe/wow-ui-source, branch `live`) or in game. Cite `Blizzard_X/File.lua:line` in `docs/DEV.md`.
  To refresh it: `git -C references/wow-ui-source pull`; to add a folder: `git -C references/wow-ui-source
  sparse-checkout add Interface/AddOns/<Name>`. If the clone is missing, re-create it (see `docs/DEV.md`).
- **Behavior reference:** XpieUI-Forever (`..\XpieUI-Forever`, `XpieUI/Core/ActionBars.lua` art panels ~L299) for
  the Action Bar 1 art order. That's an older, separate addon: read it for behavior, don't copy its structure.

## XpieUI-Core (required dependency)

- Core repo: `..\XpieUI-Core`. Its contract: `docs/XpieUI-Core-Design.md` §5 (registering, libs, messages) and §12
  (as built); changes in its `CHANGELOG.md`.
- **At the start of a session**, run `sh tools/core-changes.sh`. If Core's main has new commits, tell Xpie what
  changed and what Edit Mode should adopt, then follow `docs/CORE-SYNC.md`.
- Globals: `XpieUI_EditModeDB` only (plus Core's `XpieUI`). Use Core only through `XpieUI:NewAddon`,
  `XpieUI:Lib(name, version)`, `XpieUI:GetAddon` and messages. Never reach into Core's tables.
- `Core.lua`'s `libs` list names every lib any file looks up, at its version (a test enforces it). Every file
  after `Core.lua` starts with `local EM = ns.EM` then `if not EM then return end`, before any lib lookup.
- **Shared code goes in Core, built alongside the feature that needs it** (Xpie's rule): never add a family-wide
  helper here first, never copy Core files here. To change Core, work in an Orca worktree of XpieUI-Core on its own
  branch and open a PR there. Never edit Core's main checkout, where Core's own session works. Tell Xpie that the
  Core PR and the Edit Mode PR that depends on it go together. Fake WoW API fixes go in Core's harness.
- Saved data: Core's `DB` keeps the schema in `XpieUI_EditModeDB.schemaVersion`. To change the shape, bump `SCHEMA`
  in `Core.lua` and add `MIGRATIONS[n]`.

## Layout

| Path | Ships | What |
|---|---|---|
| `XpieUI-EditMode/` | yes | The addon. TOC order: `Locales/`, `Core.lua` (NewAddon, saved data), then feature files, `Options.lua` |
| `tests/test.lua` | no | Tests on Core's harness |
| `tools/core-changes.sh` | no | Lists Core commits since `docs/CORE-SYNC.md`'s marker |
| `docs/` | no | DESIGN, HANDOFF, DEV (source findings), CORE-SYNC |
| `references/` | no | Gitignored Blizzard UI source clone |

The handoff's planned files (`Dialog.lua`, `Position.lua`, `Strata.lua`, `Chat.lua`, `ActionBar1.lua`) are added
by their build steps.

## Commands

- Tests: `luajit tests/test.lua` from the repo root (set `XPIEUI_CORE` to test against a Core worktree).
  Every feature's math and rules get tests (HANDOFF §6). Game-only behavior gets a fake in Core's harness.
- In game: `powershell ..\XpieUI-Core\tools\link-addons.ps1 -Repo . -WowPath "D:\World of Warcraft"`, then
  restart the client once (a new addon folder needs a restart; after that `/reload` picks up edits).
- Slash: `/xui editmode` opens the settings page. `/xui debug` toggles family debug output.

## Workflow

- One branch and PR per build step (HANDOFF §4: `scaffold`, `dialog-rows`, `placement`, `strata`, `chat`,
  `bar1-art`). Never commit to `main`. Step 6 (extended ranges) waits for Xpie's inventory (DESIGN §6).
- Each PR says whether it needs `/reload` or a full restart, and lists what Xpie should check in game:
  screenshots, `/console taintLog 1` clean, and **two Edit Mode layouts** to prove per-layout saving.
- Update `docs/DEV.md` when the source or game shows something new, and DESIGN/HANDOFF only with Xpie's say-so.
