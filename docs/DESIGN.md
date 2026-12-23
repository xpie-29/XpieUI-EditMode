# XpieUI: Edit Mode (Retail) — Design v0.2

**Status:** v0.2, 2026-12-22 (Xpie's review: open questions settled) · **Owner:** Xpie · **For:** planning now, Claude Code later
**Addon:** folder `XpieUI-EditMode`, title "XpieUI: Edit Mode", `## Dependencies: XpieUI-Core`
**Handoff:** `docs/HANDOFF.md` (how to build it). **Next features:** §8 (from the addon survey, 2026-12-22). **Still to come:** Xpie's in-game inventory of every Edit Mode frame (§6). The per-frame extras in §4 grow from it.

## 1. Purpose

Build a pixel-perfect layout using **only the game's own UI**, by enhancing Blizzard's Edit Mode instead of replacing it. Someone who cares about the details gets:
- exact placement, no more relying on snapping and drag-and-drop;
- a strata (layer) setting on the action bars, and the gryphons behind or in front (§7.9);
- size ranges smaller or larger than Blizzard allows, where it matters;
- a few missing switches (chat buttons, chat clamping, …).

## 2. Scope rules (Xpie)

- **Only what Blizzard's Edit Mode can already move.** No new frames, and family addons' own frames are not registered with Edit Mode (not now).
- **Minimal changes.** The extras appear as a few rows inside Edit Mode's own settings dialog for the selected frame, built from Blizzard's controls. Everything else stays native.
- **The family rules apply:** looks like Blizzard made it, no outside libraries, beside rather than over.
- Personal use first. Publish later if it turns out well.

## 3. For every Edit Mode frame

| Feature | Detail |
|---|---|
| **X / Y readout and entry** | Shows the selected frame's offset from its anchor **in screen pixels** (§7). Until a frame's first edit, the readout names its current anchor (e.g. the Player Frame). Typed X/Y is measured from the screen's top-left (§7.6). Type an exact X or Y and press Enter. Converted to Edit Mode's own units when saved. |
| **Nudge** | Arrow buttons in our rows: 1 px, or 10 px with Shift-click. The arrow keys stay Blizzard's own nudge (§7.5). |
| **Center** | Center horizontally, vertically or both. |
| **Strata** | **Action bars only** (§7.9: Bars 1–8, Stance, Pet, Possess): a dropdown with BACKGROUND, LOW, MEDIUM, HIGH, DIALOG and "Default" (Blizzard's own) (§7). Also a frame level number. A "Restore default" button. Action Bar 1 also gets **Gryphons: In front / Behind other bars** (§4). |
| **Reset** | No reset of our own (§7.7): Blizzard's "Reset To Default Position" resets position, and the strata row's "Restore default" resets strata and level. |

**How it saves:**
- Position moves go through **Edit Mode's own position-change and save path**, so they live in the player's Edit Mode layouts. Nothing parallel.
- Edit Mode doesn't save strata or our extra settings. Those are stored **per Edit Mode layout** in `XpieUI_EditModeDB.layouts[layoutKey][systemKey]` (layout key: §7.8). They're re-applied on login, on layout change (`EDIT_MODE_LAYOUTS_UPDATED`), and after Edit Mode closes.
- **Combat:** protected frames (action bars and others) can't change strata or position in combat. Changes wait in Core's `RunOutOfCombat` queue, and the panel says "Applies after combat".

## 4. Per-frame extras known so far

| Frame | Extra | Notes / to verify in game |
|---|---|---|
| **Action Bar 1** | **Its art behind every other action bar's art** (as XpieUI-Forever does). | Check in retail: does Action Bar 1 still have its own art (end caps, the bar's border art) when "Hide Bar Art" is off, and can it overlap the other bars? If it does, the option is a checkbox that drops that art's draw layer or strata below the other bars'. |
| **Chat Frame** | **Show / hide the buttons around the chat panel**, each separately: the chat menu button, channel button, social / quick-join button, voice and text-to-speech buttons, and the button column beside the chat. | Hiding them is visual only; the slash commands and keybinds keep working. Verify the button frame names in the 12.1.7 source. |
| **Chat Frame** | **Unclamp from the screen** so it can sit partly off screen, allowed **only while its buttons are hidden** (Xpie). | The chat frame is clamped by the game with insets; unclamping sets it unclamped with zero insets. If the buttons are turned back on, clamp again. |
| **Objective Tracker** | **An overall scale**, and a **text size below Blizzard's minimum**. | Edit Mode already has height (and text size). Confirm in game which settings exist and their ranges. |
| **Any size slider** | **Wider ranges**: smaller and larger than Blizzard allows, where Xpie asks for it per frame. | Edit Mode may reject or clamp out-of-range values when it loads a layout. So the extended value is stored by us and applied on top of Blizzard's: Blizzard's slider stays at its limit, and our row holds the rest. |

## 5. Building it in steps

1. **Extra rows** inside Edit Mode's settings dialog for the selected frame, shown and hidden with it. X/Y readout only.
2. **Placement:** typed X/Y, nudge, center, reset, through Edit Mode's save path.
3. **Strata and level** on the action bars, plus Action Bar 1's gryphons behind or in front (§7.9), saved per layout, combat-safe.
4. **Chat:** button toggles and unclamping.
5. ~~Action Bar 1 art order~~: folded into step 3 (§7.9).
6. **Extended ranges and extra settings,** frame by frame from the inventory (§6).

Each step is one branch and pull request. Test each one in game with a second Edit Mode layout, to prove the per-layout saving works.

## 6. Inventory sheet (for Xpie's pass through Edit Mode)

For each frame Edit Mode lets you select, note what's missing. Blank rows are fine; only list frames where you want something.

| Edit Mode frame | Blizzard's settings today (and ranges) | Want smaller / larger? | Missing setting I want | Strata default OK? |
|---|---|---|---|---|
| Action Bar 1 | | | | |
| Action Bars 2–8 | | | | |
| Stance Bar / Pet Bar / Possess Bar | | | | |
| Extra Action & Zone Ability | | | | |
| Player Frame | | | | |
| Target Frame / Target of Target | | | | |
| Focus Frame | | | | |
| Party Frames / Raid Frames | | | | |
| Boss Frames / Arena Frames | | | | |
| Cast Bar | | | | |
| Minimap | | | | |
| Objective Tracker | | | | |
| Buff Frame / Debuff Frame | | | | |
| Chat Frame | | | | |
| Bags / Micro Menu | | | | |
| Status bars (experience, reputation, honor) | | | | |
| Encounter Bar / Talking Head / HUD Tooltip | | | | |
| Loot Window / Vehicle Leave Button | | | | |
| Cooldown Manager (essential, utility, buffs) | | | | |
| Damage Meter | | | | |
| Personal Resource Display | | | | |
| *(anything else Edit Mode lists)* | | | | |

The frame list is from memory; go by what Edit Mode actually shows in 12.1.x.

## 7. Decisions (Xpie, 2026-12-22)

1. **The strata dropdown offers BACKGROUND, LOW, MEDIUM, HIGH and DIALOG, plus Default.** FULLSCREEN and TOOLTIP are left out, so no frame can cover menus and tooltips.
2. **X/Y are in screen pixels:** 1 = one pixel on the screen at the current UI scale. The addon converts to and from Edit Mode's own units when reading and saving. The tooltip on the boxes says "Screen pixels from the frame's anchor".
3. **The extra controls sit inside Blizzard's settings dialog** for the selected frame, as extra rows at the bottom built from the dialog's own controls, so they look native. The dialog grows to fit. Frames whose dialog has no room add a "More" row that expands.

Settled after the 12.1.7 source check (`docs/DEV.md`, "Decisions for Xpie"), Xpie, 2026-12-22:

4. **Moving frames accepts a taint risk, with safeguards, pending an in-game test.** Typed X/Y and nudge call Edit Mode's own move functions (as Blizzard's arrow keys do), which can leave tainted values that might block an action bar in the next fight. Moves are refused in combat ("Applies after combat") and we never write Edit Mode's saved data. Step 2 starts with the four in-game tests in DEV.md §2. If they show blocked actions, stop and report to Xpie before going further.
5. **The arrow keys stay Blizzard's.** They nudge in the frame's own units (about 0.9–2 px). Pixel steps come from the arrow buttons in our rows (1 px, Shift-click 10 px). We never take over key handling.
6. **Typed X/Y is measured from the screen's top-left**, which is what Edit Mode saves after any nudge or typed move (a few frames, such as Arena, use top-right or top middle). That re-pin happens on the first edit: snapped frames stop following their partner, and bars leave Blizzard's automatic stacking. Before then, the readout names the frame's current anchor.
7. **No combined reset.** Blizzard's "Reset To Default Position" resets position only (unsaved until Save). The strata row's "Restore default" resets strata and level only.
8. **Layouts:**
   - **Keys:** our per-layout data is keyed by layout name. Character layouts get the character in front (`char:<Name-Realm>:<layout>`).
   - **Following Blizzard:** we follow rename, delete and copy, so settings move, go away or duplicate with their layout. A rename made while this addon is disabled orphans that layout's settings.
   - **Presets:** our strata and level rows are **disabled on preset layouts** (Modern, Classic, Gamepad), with a note to copy the layout first, as Blizzard does for its own settings there.

Changed by Xpie, 2026-12-22, before step 3:

9. **Strata only where it matters: the action bars.** The strata dropdown and frame level are on Action Bars 1–8, the Stance Bar, the Pet Bar and the Possess Bar, and on no other frame (this replaces "every frame" in §3). Action Bar 1 also gets **Gryphons: In front** (Blizzard's default) **/ Behind other bars**. In retail the gryphons (wyverns for the Horde) are part of Action Bar 1, not their own Edit Mode frame. This is DESIGN §4's Action Bar 1 art option, so build step 5 is folded into step 3.
10. **Bar 1's look on any bar.** Every action bar (2–8, Stance, Pet, Possess) gets an option to add Action Bar 1's border art and button backgrounds (the button slots), so it matches Bar 1. Behavior reference: XpieUI-Forever's "Normal look" panel (`XpieUI/Core/ActionBars.lua`). Gryphons stay Bar 1's own.
11. ~~**Padding down to 0.**~~ **Dropped by Xpie (2026-12-22):** it can't be done without writing fields that Blizzard's secure bar layout reads (`minButtonPadding`/`buttonPadding`, DEV.md §6), and the taint risk to protected code isn't worth it. Kept below for the record.
    Original: **Padding down to 0.** Blizzard's Padding slider on action bars stops at 2 (`EditModeSettingDisplayInfo.lua:83-88`, min 2, max 10). Our row allows 0 and 1, per layout, on top of Blizzard's, as §4's "wider ranges" describes. This is the first piece of step 6. The source check comes first: padding is a field Blizzard's secure bar layout reads (`buttonPadding`, `EditModeSystemTemplates.lua:1103-1110`), so how to set it without taint must be found before building.
12. **More on the Chat Frame's dialog** (Xpie, 2026-12-22). All rows in the chat's Edit Mode dialog:
    - **Narrower width:** down to **200** (Blizzard's slider stops at 250). Per layout, like Blizzard's width. Our row applies only while Blizzard's Width is at its 250 minimum; moving Blizzard's slider up hands the width back to it (§4's "wider ranges" rule).
    - **Color names by class:** a checkbox using the game's own `chatClassColorOverride` setting. Ticked: names are class-colored in every channel. Unticked: back to each channel's own tick in the chat tab settings (Blizzard's normal behavior). It never forces colors off.
    - **Timestamps:** a dropdown mirroring Blizzard's Options > Social > Chat Timestamps (`showTimestamps`): None plus Blizzard's six formats. It changes Blizzard's own setting, so both places agree. No setting of ours.
    - **Edit box at the top:** every chat window's edit box goes above its window instead of below (account-wide). The exact spot is tuned in game once Xpie sees it (it meets the chat tabs).

12b. **Small items after the chat dialog** (Xpie, 2026-12-22). Each one in its own branch and PR.
    - **Hide Micro Menu / Hide Bag Bar:** a checkbox in each one's own Edit Mode dialog, **per layout**. While Edit Mode is open, a hidden one shows faded, so it can still be selected and unticked. The micro menu still appears on vehicle and pet battle bars, where Blizzard moves it out of its container.
    - ~~**Quest tracker width**~~ **Dropped by Xpie (2026-12-22): too risky** (DEV.md §5, step 4d: resizing the tracker may run its whole update as ours and taint the protected quest item buttons). Xpie may later make a separate addon that replaces the quest tracker with one we fully control. Kept below for the record.
      Original: **200 to 400** (Blizzard's is a fixed 260), per layout, a row in the tracker's dialog. Applied out of combat, because the tracker holds protected quest item buttons. The header art may need tuning at the ends of the range.
    - **Show on Mouseover for action bars:** **every action bar** (1–8, Stance, Pet, Possess), per layout. The bar fades to an **adjustable opacity** (0–100%) when the mouse isn't over it, and comes back while the mouse is over it, its flyout is open, or a spell is being dragged. Always fully shown in Edit Mode. Bar 1's gryphons and our bar art fade with their bar. It works by transparency only, so it works in combat. A bar Blizzard keeps hidden stays hidden. **Also on the minimap and the quest tracker** (Xpie: important, and wanted beyond bars). The same two rows in their dialogs. They show only on mouseover and in Edit Mode; the flyout and cursor rules are for bars. **And on the Micro Menu and the Bag Bar** (Xpie, from using it). **Hide Minimap** joins Hide Micro Menu / Hide Bag Bar. Where a frame has both, Hide wins: its mouseover row is greyed out while it's hidden. The tracker keeps just Show on Mouseover.

## 8. Next features, from the addon survey (Xpie, 2026-12-22)

A survey of Edit Mode addons on CurseForge (Dec 2026) found four gaps that fit this addon's goal. Each one is credited in `README.md` (Credits). **They're ideas only:** read the other addons to learn the behavior, write our own code, and never copy theirs. If any code is ever reused from an MIT addon, keep its copyright notice with it. LayoutJunkie is "All Rights Reserved", so use nothing from it but the idea.

13. **Guide lines.**
    - **Where:** a "Guides" section on Edit Mode's own main window, under its grid settings. It holds a show/hide checkbox and an "Add guide" row: vertical or horizontal, a position in **screen pixels** (like our X/Y), and a mirror option that adds the matching line on the other side of the screen's center.
    - **Snapping:** guides join **Edit Mode's own snapping** (the magnetism the grid uses), so dragged frames snap to them as they do to the grid. They're also drawn as thin lines while Edit Mode is open, and never outside it.
    - **Managing them:** a list of guides, each with its position editable and a delete button.
    - **Saving:** account-wide, applied to every layout.
    - **Source check first:** how Edit Mode's magnetism manager collects snap lines, and whether extra lines can be added without taint (DEV.md). If they can't, guides stay visual only, with no snapping, and Xpie is told before building.
    - Credit: Edit Mode Guide Lines.
    - **Status (2026-12-22, branch `guides`, awaiting Xpie's in-game test and decisions):** built on the Options > AddOns page, not Edit Mode's main window. The source check found guides **can't** join Edit Mode's own magnetism without taint (DEV.md §9), so they snap through our own move path after Blizzard's drop instead. Xpie decides whether to keep that snapping.
14. **Hide the settings dialog while dragging.**
    - While a frame is being dragged in Edit Mode, its settings dialog fades out and comes back when the drag ends, so you can see what's under it. This changes only the dialog's transparency; never hide or move it.
    - A checkbox on Edit Mode's main window, **on by default**.
    - Idea: a player's request on Blizzard's forums; no addon does it.
15. **Snap to screen edge.**
    - **Where:** buttons in our placement rows: Left, Right, Top and Bottom edge.
    - **What they do:** move the selected frame flush to that edge, through the same move path and combat rule as typed X/Y (§7.4). Measured from the frame's visible edges, correct at any frame scale.
    - Credit: PrecisionEdit.
16. **A layout library beyond Blizzard's limit, shared by all characters.**
    - Blizzard allows 5 account layouts plus 5 per character. We add a **library** (account-wide) on Edit Mode's main window:
      - "Save current layout to library" (with a name)
      - "Load from library", which puts a saved layout into a chosen Blizzard layout slot
      - delete and rename
    - **No direct writes:** layouts go in and out only through **Blizzard's own layout export and import strings**; we never write Edit Mode's saved data. Each library entry also keeps our extras for that layout (strata, gryphons, Bar 1 look, chat width), so loading brings them back.
    - **Other characters:** the library is account-wide, so any character can load any saved layout.
    - **Source check first:** the export and import calls Edit Mode itself uses (`C_EditMode` and the layout dialogs), and whether calling them from an addon taints (DEV.md).
    - Credits: LayoutJunkie (more layouts), Squid (layouts carried to other characters).

**Build order:** after the current steps.
- 14 first (smallest).
- Then 15, which joins the placement rows.
- Then 13, after its source check.
- Then 16, after its source check.

One branch and pull request each, as before.
