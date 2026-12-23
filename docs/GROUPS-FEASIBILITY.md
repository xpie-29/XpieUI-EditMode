# Groups in Edit Mode: feasibility study

Xpie's request (2026-12-22): put several Edit Mode frames into a group, the "bar central" of three action
bars, the gryphons, the XP bar, the rep bar and the pet bar. The group then has shared settings, such as
mouseover fade. Most important, the group moves together: you can grab it and move it, or move it with our
controls.

Research only, from Blizzard's 12.1.7 source. Paths are under `references/wow-ui-source/Interface/AddOns/`.
"Engine" marks behavior the Lua can't show; those points need an in-game test. **Nothing is decided:**
building any of this waits for Xpie's say-so.

## Verdict

| Part | Verdict | Why |
|---|---|---|
| Group membership, per layout | **Feasible, no taint risk** | Our own data: `layouts[layoutKey].groups`. Strata's rename, delete and copy hooks already carry the whole `layouts[key]` table, so groups follow their layout. Off on presets, like our other rows. |
| Shared settings (Show on Mouseover) | **Feasible, no taint risk** | Alpha only (BarFade). Group rule: the mouse over any member shows every member. |
| Move together with our X/Y, nudge and center rows | **Feasible.** The same risk Xpie already accepted for our moves (DESIGN §7.4), applied to several frames | `BreakFrameSnap` on each member. It doesn't check selection (`Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:737-768`). One Save writes every member (`EditModeManager.lua:1655-1660`). |
| Move together on drag, applied when dropped | **Feasible** | Approach B below. |
| Move together live, during the drag | **Partly** | Live for free only through Blizzard's own anchoring (approach A). Otherwise we draw preview outlines while dragging, and the real frames jump on drop. |
| Selecting several frames at once | **Not available** | `SelectSystem` selects exactly one frame (`EditModeManager.lua:732-746`; `EditModeSystemTemplates.lua:852-860`). We can only draw our own outline around a group. |
| The group as its own Edit Mode frame | **Not within our rules** | It would mean registering a new frame (`RegisterSystemFrame`, `EditModeManager.lua:220-222`), which CLAUDE.md forbids. |

## What the source shows

- **Edit Mode already has a kind of group: snapping.**
  - A frame snapped onto another system is anchored to it. The target lists it in `snappedFrames` (`EditModeSystemTemplates.lua:13-17, 144-150, 700-728`).
  - The anchor is saved by the target's name (`EditModeManager.lua:258-270, 316-370`).
  - Dragging the target moves the frames anchored to it, live (engine).
  - Magnetism only links frames that touch, within 8 units (`EditModeUtil.lua:119-121, 165-186, 465-472`).
  - **Players can do this today with no addon:** with Snap on, snap Bar 2 onto Bar 1, then drag Bar 1.
- **Blizzard breaks those links in several places:**
  - dragging or nudging the follower (`:49-78, 894-904`);
  - hiding the target, when the target is an action bar (`ActionBar.lua:327-336`; `EditModeSystemTemplates.lua:157-163, 714-717`);
  - Bar 1 hides in vehicles and on the override bar (`Blizzard_ActionBarController/ActionBarController.lua:229-231`), so links to Bar 1 break after any vehicle until layouts reload;
  - Reset To Default Position (`:311-319`);
  - Save, for Boss, Arena, Party, Raid and the Objective Tracker (`:107-115`).
- **Retail's bottom bars don't follow Bar 1.** Bars still in their default spot stack from a fixed point and skip any bar that's been moved (`EditModeManager.lua:641-726`). Moving Bar 1 drops Bar 2 into Bar 1's old place. So a group move must first record where every member is, then put each at that spot plus the move. It must never use "where it is now, plus the move".
- **Drag hooks:**
  - `OnDragStop` calls `ClearSnapPreviewFrame()` **before** the frame settles and is saved (`EditModeSystemTemplates.lua:894-917`).
  - A group drag can share the drag-start hook with DialogFade (PR #11).
  - The drop needs a post-hook on `EditModeManagerFrame:OnSystemPositionChange(frame)` (`EditModeManager.lua:372-386`). That hook also fires for arrow keys and for our own moves, so it needs a guard against itself.
- **Our `Position.CanMove` refuses a frame that isn't selected.** It goes through `CanBeMoved()`, which is `isSelected and not isLocked` (`:882-884`). Group moves need a version that checks only combat and locking.
- **Members:**
  - **Gryphons** are `MainActionBar.EndCaps`, a child of Bar 1. Retail has no separate end-cap frame (DEV.md §6), so they always move with Bar 1.
  - **The XP and rep bars are Edit Mode systems:** `MainStatusTrackingBarContainer` and `SecondaryStatusTrackingBarContainer` (`Blizzard_StatusTrackingBar/Mainline/StatusTrackingBar.xml:34-56`).
  - **A hidden member** (Bar 2 turned off, the pet bar with no pet) has no position. Skip it.
  - **Members still in Blizzard's containers** leave them first, as `Position.Move` already does.

## Approaches

**A. Blizzard's own anchors.** Members are anchored to a leader, and the link is saved in Blizzard's layout.
- **Pros:** live, fully native dragging. It works without the addon.
- **Cons:**
  - Making a link from our code writes into the leader's `snappedFrames` table from addon code. Blizzard's code later loops over that table and moves protected bars, often in combat (Bar 1 hiding on entering a vehicle). That's a plausible path to a blocked action. This is reasoned from the source, not tested.
  - Links break silently in all the places listed above.
  - Gaps between members would need code.
- **Taint risk:** medium to high.

**B. Follow the move (recommended).** Every member stays pinned to the screen. When one member moves, we move the others by the same amount.
- **How it works:**
  - At drag start, we record where every member is.
  - When the frame is dropped (out of combat), we move each other member to its recorded spot plus the move. That goes through the same path as our X/Y, which is already in use.
  - Frames already anchored to the moved frame, directly or through other frames, are skipped, so they aren't moved twice.
  - Dropping one member onto another counts as adjusting inside the group, and nothing else moves.
  - The same code drives nudge and X/Y for the whole group. Center uses the group's combined edges.
  - A **Move Group Together** checkbox (on by default) lets you adjust one member alone.
- **Live preview:** our own outlines, in Blizzard's selection art with the mouse off, follow the dragged frame. No taint risk.
- **Pros:** no new kind of risk; it reuses the move path Xpie already accepted. Blizzard's arrow keys become group moves too.
- **Cons:** the real frames jump on drop. More frames are moved each time. A frame that sits between pixels may shift by up to 1 px, once.
- **Taint risk:** low to medium, the same as our X/Y rows.

**C. Our own group handle.** A box of ours around the group; dragging it moves every member.
- **Cons:**
  - It sits over the members' own selection frames and fights them for clicks.
  - It doesn't snap.
  - It looks least like Blizzard made it.
- **Effort:** high.

## Recommendation

Build B, in phases:
1. Membership, the group's fade, and group moves through our rows.
2. Follow on drop.
3. Preview outlines while dragging.

Don't make anchors from code (A), but respect the snaps players make themselves.

**UI:**
- A **Group** dropdown row in each frame's settings: None, the existing groups, and New Group (named in a Blizzard-style popup).
- The group's Show on Mouseover, Faded Opacity and Move Group Together rows in the same section.
- A list of groups on the Options > AddOns page.
- The Action Bar dialog is already crowded, so this needs the "More" row (DESIGN §7.3).

## Test in game before building

1. **Blizzard's own snapping:**
   - With Snap on, snap Bar 2 to the top of Bar 1, then Save.
   - `/dump MultiBarBottomLeft:GetPoint(1)` should show `MainActionBar`.
   - Drag Bar 1: does Bar 2 follow live?
   - Ride a vehicle and run the `/dump` again: does it now say UIParent?
2. **The four taint tests in DEV.md §2:** the docs don't record that they were run. Groups multiply our moves on protected bars, so run them first.
3. **Moving a frame that isn't selected:**
   - In Edit Mode, with another frame selected, `/run MultiBarBottomRight:BreakFrameSnap(10,0)`.
   - Does Save light up?
   - Does the move survive Save and `/reload`?
   - Is the taint log clean after combat?
4. **Several moves at once:**
   - With `/run`, move Bars 2 and 3 by 20 px each.
   - Save and close Edit Mode.
   - Fight with a bar set to "In Combat" visibility, then check the taint log.
5. **The stack:** with Bars 1-3 in their default spots, nudge Bar 1 with our arrows. Bar 2 should drop into Bar 1's old place, which is why moves record positions first.
6. **Protection:**
   - `/dump MainStatusTrackingBarContainer:IsProtected(), MinimapCluster:IsProtected()`.
   - Try dragging a bar in Edit Mode during combat.
