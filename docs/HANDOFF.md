# XpieUI: Edit Mode — Handoff for Claude Code

**Date:** 2026-12-22 · **Owner:** Xpie · **Repo:** `xpie-29/XpieUI-EditMode`, local `C:\Users\xanec\Documents\Projects\XpieUI-EditMode`
**Read first:** `docs/DESIGN.md` (what to build and why). This file covers how to build it in this repo.

## 1. Family rules (from XpieUI: Core)

These come from the Core design doc. Ask Xpie for it if it isn't in `..\XpieUI-Core\docs`.

- **It looks like Blizzard made it.** No outside libraries, no packaged fonts. Use Blizzard art, templates and font objects. Settings live only in Blizzard's Options > AddOns, under the **XpieUI** category.
- **Beside, not over.** Never override or compete with a built-in system. Here that means Edit Mode stays in charge: we add rows to its dialog and save positions through its own path.
- **Core is required.** `## Dependencies: XpieUI-Core`. Use `XpieUI:NewAddon`, `XpieUI:Lib(...)`, family messages, Core's `Settings` helpers and `XpieUI:RunOutOfCombat`. If you need something shared that Core doesn't have yet, build it in Core at the same time (decision 5). Never copy it here.
- **Names:** the folder is `XpieUI-EditMode` and the title is `XpieUI: Edit Mode`.
- **Tooling** is found by sibling path: `..\XpieUI-Core\tools` (the test harness and the core-path helper). Never copy Core files into this repo.

## 2. Repo layout to create

```
XpieUI-EditMode/                 (repo root)
├── XpieUI-EditMode/             the addon folder that ships
│   ├── XpieUI-EditMode.toc
│   ├── Core.lua                 NewAddon("editmode", …), saved data, layout tracking
│   ├── Dialog.lua               our rows inside Edit Mode's settings dialog
│   ├── Position.lua             screen-pixel X/Y, nudge, center, reset (Edit Mode's save path)
│   ├── Strata.lua               per-layout strata/level, re-apply, combat queue
│   ├── Chat.lua                 chat button toggles + unclamp
│   ├── ActionBar1.lua           Bar 1 art order (only if it applies in retail, see DESIGN §4)
│   ├── Options.lua              the page under XpieUI in Options > AddOns
│   └── Locales/enUS.lua
├── tests/                       on Core's harness (loaded by sibling path)
├── docs/DESIGN.md · docs/HANDOFF.md
├── CLAUDE.md                    conventions (copy the family rules above in short form)
└── README.md
```

**TOC:**
```
## Interface: <same as XpieUI-Core's TOC>
## Title: XpieUI: Edit Mode
## Notes: Pixel-exact placement, strata and a few extra settings inside Blizzard's Edit Mode.
## Author: Xpie
## Version: @project-version@
## Dependencies: XpieUI-Core
## SavedVariables: XpieUI_EditModeDB
## X-XpieUI-MinAPI: 1
```

## 3. Before writing code: check the 12.1.7 UI source

Write what you find into `docs/DEV.md`, citing files and line numbers.

1. **Edit Mode's settings dialog** (`EditModeSystemSettingsDialog`): how its rows are built, how a selected system is reported (`EditModeManagerFrame` selection events or hooks), and whether rows can be added without taint.
2. **Edit Mode's position save path:** how a system's anchor and offset are stored and saved (`OnSystemPositionChange`, `SetHasActiveChanges`, layout save). Our moves must go through it.
3. **Unit conversion:** Edit Mode's stored offsets compared with screen pixels at the current UI scale (`GetEffectiveScale`, the physical screen height).
4. **Layout events:** `EDIT_MODE_LAYOUTS_UPDATED`, the active layout name, and layout switching.
5. **Chat frame:** the names of the buttons around ChatFrame1 (menu, channels, social / quick join, voice, text-to-speech, the button frame), and how chat clamping and its insets are set.
6. **Action Bar 1:** does its art (end caps, border) exist and overlap the other bars? Report back before building DESIGN §4's art option.
7. **Taint:** which of these frames are protected. List what must wait until combat ends.

## 4. Build order (one branch and pull request per step)

| Step | Branch | Done when |
|---|---|---|
| 0. Scaffold | `scaffold` | Loads with Core, `/xui editmode` opens its page under XpieUI. Tests run on the harness. |
| 1. Dialog rows | `dialog-rows` | Selecting any Edit Mode frame shows our rows at the bottom of its settings dialog, with an X/Y readout in screen pixels. The rows hide with the dialog. No taint errors with `/console taintLog 1`. |
| 2. Placement | `placement` | First the four taint tests (DEV.md §2; stop and report if actions are blocked). Then typed X/Y (from the screen's top-left), nudge buttons (1 px; Shift-click 10 px; arrow keys stay Blizzard's), center X/Y/both, refused in combat. No reset of our own (DESIGN §7.7). Saved through Edit Mode, so it survives `/reload` and appears in that layout only. |
| 3. Strata | `strata` | Strata dropdown (Default, BACKGROUND–DIALOG) and frame level on the action bars (Bars 1–8, Stance, Pet, Possess; DESIGN §7.9), plus Gryphons In front / Behind other bars on Action Bar 1. Saved per layout (DESIGN §7.8: name key, character prefix, following rename/delete/copy; disabled on presets), re-applied on login and layout switch, waits until combat ends with a "Applies after combat" note, and "Restore default" works. |
| 4. Chat | `chat` | Each chat button can be shown or hidden. Unclamp works only while the buttons are hidden, and showing a button again re-clamps the frame. |
| 5. Action Bar 1 art | — | Folded into step 3 (DESIGN §7.9). |
| 6a. Bar art | `bar-art` | Any action bar can show Action Bar 1's border and button backgrounds (DESIGN §7.10), saved per layout, matching Bar 1's look at every Icon Size and orientation. |
| 4b. Chat extras | `chat-extras` | Narrower width (200), class-colored names, timestamps, edit box at the top (DESIGN §7.12). |
| 4c. Hide micro menu / bag bar | `hide-bars` | DESIGN §7.12b. |
| 4d. Quest tracker width | — | Dropped (DESIGN §7.12b): taint risk to the quest item buttons. |
| 4e. Bar mouseover | `bar-mouseover` | DESIGN §7.12b. |
| 8.13 Guides | `guides` | DESIGN §8.13, DEV.md §9: lines drawn in Edit Mode, managed on the Options page, snapping by our own move after Blizzard's drop. Awaiting Xpie. |
| 6b. Padding 0 | — | Dropped (DESIGN §7.11): it needs writes to fields the secure bar layout reads. |
| 6. Extended ranges | later | The rest waits for Xpie's inventory (DESIGN §6). |

**Every pull request:** screenshots in game, plus notes on whether a `/reload` or a full restart is needed. Test with **two Edit Mode layouts** to prove per-layout saving.

## 5. Saved data

```lua
XpieUI_EditModeDB = {
  schema = 1,
  layouts = {                      -- by Edit Mode layout name
    ["<layout name>"] = {
      ["<systemKey>"] = { strata = "HIGH", level = 5, extra = { … } },
    },
  },
  chat = { hide = { menu = true, channels = true, … }, unclamped = true },  -- account-wide
}
```

`systemKey` = Edit Mode's system ID plus its index (Action Bar 2, for example). Positions are **not** stored here, because Edit Mode stores them.

## 6. Tests (on Core's harness)

- screen-pixel ↔ Edit Mode unit conversion at UI scales 0.64, 0.71 and 1.0
- nudge and center math
- per-layout strata: save, switch layout, re-apply, restore default
- the combat queue: a change made "in combat" applies only after combat ends
- the chat unclamp rule: it's refused while any button is shown, and re-clamps when one is turned on

## 7. Open items

- The **inventory** (DESIGN §6) comes from Xpie after a pass through Edit Mode in game. Step 6 is built from it.
- If step 1's source check shows rows **can't** be added inside Blizzard's dialog without taint, stop and report back to Xpie before falling back to docking beside it.
