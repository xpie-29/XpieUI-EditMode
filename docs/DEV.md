# XpieUI: Edit Mode — Dev notes (12.1.7 source check)

**Source:** `wow-ui-source` commit `1b7e710`, build 71586 (2026-12-18). **Checked:** 2026-12-22.
All paths are relative to `references/wow-ui-source/Interface/AddOns/`. For retail, `[Family]` files load from `Mainline/` and `[Game]` files from `Standard/` (see `Blizzard_EditMode/Blizzard_EditMode.toc` and `Blizzard_ActionBar/Blizzard_ActionBar.toc`). Enum values come from `Blizzard_APIDocumentationGenerated/EditModeManagerConstantsDocumentation.lua` (abbreviated below as `EMConstantsDoc`).

**Notes on taint.** The taint claims below come from reading this source together with WoW's taint rules. Those rules are engine behavior, not Lua source:
- When secure code reads a value that addon code wrote, the rest of that execution becomes tainted.
- `hooksecurefunc` post-hooks do not taint the caller.
- `securecall` and `secureexecuterange` contain taint to a single call.

Every taint verdict must be confirmed in game with `/console taintLog 1` (use `2` for more detail) and by entering combat afterwards.

---

## 1. Settings dialog (`EditModeSystemSettingsDialog`)

### How it's built
- **Frame:** `EditModeSystemSettingsDialog` inherits `EditModeBaseDialogTemplate, ResizeLayoutFrame`. Its parent is UIParent, its strata is `DIALOG` at level 200, and it is movable and clamped. It uses `widthPadding` and `heightPadding` of 40 (`Blizzard_EditMode/Shared/EditModeDialogs.xml:254-262`).
- **Children:**
  - `Title` (`:265`), `Border` and `CloseButton`. The Border and CloseButton are `ignoreInLayout` (`:273-285`).
  - **`Settings`**: a `VerticalLayoutFrame` with spacing 2, anchored under the Title (`:286-294`).
  - **`Buttons`**: a `VerticalLayoutFrame` with spacing 2 (`:295-319`). It holds:
    - `RevertChangesButton` (`layoutIndex` 1, 180×28, `:303-307`);
    - a `Divider` texture (`layoutIndex` 2, 330×16, hidden by default, `:311-316`);
    - pooled "extra buttons" from `EditModeSystemSettingsDialogExtraButtonTemplate` (330×28, `:247-252`).
- **Pools:** `OnLoad` creates frame pools for `EditModeSettingDropdownTemplate`, `EditModeSettingSliderTemplate` and `EditModeSettingCheckboxTemplate` on `self.Settings`, and a button pool for extra buttons on `self.Buttons` (`EditModeDialogs.lua:482-502`).
- **Rows:** `UpdateSettings` releases and re-acquires every row on each update (`EditModeDialogs.lua:598-643`).
  - Rows come from `EditModeSettingDisplayInfoManager:GetSystemSettingDisplayInfo(system)`, filtered by `systemFrame:ShouldShowSetting`. Each row is given `layoutIndex = index` (`:605-627`).
  - It then re-anchors `self.Buttons`: under the Title if there are no settings, otherwise under `Settings` (`:629-641`).
- **Extra buttons:** `UpdateExtraButtons` releases all of them and calls `systemFrame:AddExtraButtons(pool)` (`:651-657`). By default this adds **"Reset To Default Position"** as `layoutIndex` 3 (`EditModeSystemTemplates.lua:538-547`). Action bars also add **Quick Keybind Mode** (4) and **Action Bar Settings** (5) (`EditModeSystemTemplates.lua:1218-1238`). There is no `HideButton` in this build.
- **Sizing:** `UpdateSizeAndAnchors` re-anchors the dialog when the system type changes (`resetDialogAnchors`), then calls `self:Layout()` (`EditModeDialogs.lua:545-554`). The default anchor is BOTTOMRIGHT of UIParent at (-250, 200) (`EditModeSystemTemplates.lua:433-435`).
  - `ResizeLayoutMixin:Layout()` sizes the dialog to the extents of **every shown child or region that is not `ignoreInLayout`**. It ignores `layoutIndex` (`IgnoreLayoutIndex` returns true) and calls `child:Layout()` on children that are layout frames (`Blizzard_SharedXML/LayoutFrame.lua:475-477, 495-543`, child filter `:33-42`, `IsLayoutFrame` `:6-8`).

### How the dialog learns the selection
1. A click on a system's Selection frame calls `EditModeManagerFrame:SelectSystem(parent)` (`EditModeSystemTemplates.lua:3407-3409`).
2. `SelectSystem` then calls `secureexecuterange(... systemFrame:SelectSystem())` (`EditModeManager.lua:732-746`).
3. The system's own `SelectSystem` then calls `EditModeSystemSettingsDialog:AttachToSystemFrame(self)` (`EditModeSystemTemplates.lua:852-860`).
4. `AttachToSystemFrame` sets `attachedToSystem`, sets the title, calls `UpdateDialog` and shows the dialog (`EditModeDialogs.lua:537-543`).

Deselecting:
- `ClearSelectedSystem` hides the dialog. It runs as a secure delegate when called securely or out of combat (`EditModeManager.lua:748-768`).
- The dialog's `OnHide` clears `attachedToSystem` (`EditModeDialogs.lua:504-509`).

EventRegistry events:
- `EditMode.Enter` (`EditModeManager.lua:105`)
- `EditMode.Exit` (`:124`)
- `EditMode.SavedLayouts` (`:1659`)

There is no "system selected" EventRegistry event. EventRegistry dispatch goes through `secureexecuterange` / `securecallfunction`, so our callbacks don't taint the trigger (`Blizzard_SharedXMLBase/CallbackRegistry.lua:184-213`).

### When it re-lays-out
`UpdateDialog(systemFrame)` runs from all of these:
- `AttachToSystemFrame`
- `OnSystemPositionChange` (`EditModeManager.lua:382`)
- `EditModeSystemMixin:UpdateSystem` (`EditModeSystemTemplates.lua:397`)
- `UpdateSystemSetting` for non-bulk changes (`:415`)
- `ResetToDefaultPosition` (`:317`)

Each step early-outs unless `systemFrame == self.attachedToSystem`. Blizzard's own rows are rebuilt every time. Frames we parent to the dialog are never released by these pools.

### Keyboard
The dialog has `OnKeyDown`/`OnKeyUp` scripts (`EditModeDialogs.xml:326-327`).
- `OnKeyDown` forwards every key except PRINTSCREEN and ESCAPE to `attachedToSystem:OnKeyDown` (`EditModeDialogs.lua:511-521`).
- That runs `ProcessMovementKey`, which **already nudges the selected frame 1 unit, or 10 with Shift, on the arrow keys** (`EditModeSystemTemplates.lua:49-93`). See §2 for what a "unit" is.

### Taint assessment
- **Is the dialog secure-sensitive?** Not by itself. It's a plain frame and nothing in it is protected. But it is called *inside* secure chains that do touch protected frames:
  - `OnSystemPositionChange` calls `UpdateDialog` (`EditModeManager.lua:382`), and the surrounding chain calls `UpdateActionBarLayout`, which calls `ClearAllPoints`/`SetPoint`/`SetScale` on action bars (`:376`, `:598-726`).
  - `EditModeSystemMixin:UpdateSystem` calls `UpdateDialog` (`EditModeSystemTemplates.lua:397`) and then applies settings, such as `SetScale` on PlayerFrame (`:1660`).

  If `UpdateDialog` reads a value our code wrote, the rest of those chains runs tainted. This only matters when the dialog is attached, because every step early-outs otherwise.
- **Blizzard expects taint here.**
  - `SetHasActiveChanges` copies its argument "to clear taint" (`EditModeManager.lua:272-281`).
  - `ClearSelectedSystem` uses `CreateSecureDelegate` (`:760-768`).
  - All per-frame loops use `secureexecuterange` (`:95, 113, 231, 290, 744, 1480, 1487, 1638, 1652`).
- **Concrete hazards:**
  1. **Calling `EditModeSystemSettingsDialog:Layout()`, `MarkDirty()`, `UpdateDialog()` or `AttachToSystemFrame()` from addon code.**
     - `Layout` → `MarkClean` writes `self.dirty` (`LayoutFrame.lua:106-117`), and the next secure `Layout` reads it in `ShouldClearOnUpdateAfterClean` (`:102-104`). That makes the next secure `UpdateDialog` tainted.
     - `AttachToSystemFrame` writes `attachedToSystem`, which every secure `UpdateDialog` step reads.
  2. **Setting any field that Blizzard's layout code reads on frames we add.** This means `layoutIndex`, `ignoreInLayout`, `includeAsLayoutChildWhenHidden`, `includeInLayout`, `IsLayoutFrame`, `expand`, `align`, `topPadding` and so on. `Layout()` reads these on every child of the dialog (`LayoutFrame.lua:33-42, 6-8`). A tainted read there taints `UpdateDialog`.
  3. **Using Blizzard's setting-row templates** (`EditModeSettingSlider/Dropdown/CheckboxTemplate`) for our rows. Their handlers call `EditModeSystemSettingsDialog:OnSettingValueChanged`, which calls `EditModeManagerFrame:OnSystemSettingChange` (`EditModeTemplates.lua:30-31, 166`; `EditModeDialogs.lua:659-663`), and that writes into the active layout's settings. Use the inner visual templates instead:
     - `MinimalSliderWithSteppersTemplate` (`EditModeTemplates.xml:122`)
     - `WowStyle1DropdownTemplate` (`:96`)
     - the `UI-CheckBox-*` textures (`:140-148`)
     - `UIPanelButtonTemplate` (as in `EditModeDialogs.xml:243-245`)
     - `GameFontHighlightMedium` labels
  4. **Writing keys onto `systemFrame`, `systemFrame.systemInfo`, `EditModeManagerFrame` or `EditModeManagerFrame.layoutInfo`.** All of these are read by secure code in combat-reachable paths (§2, §7).
  5. **`hooksecurefunc` on mixin tables** (`EditModeSystemMixin.X`) does nothing for existing frames. `Mixin` copied the functions onto each frame at load, so hook the frame (`hooksecurefunc(frame, "X", …)`) or the singleton (`EditModeSystemSettingsDialog`, `EditModeManagerFrame`).

### Verdict: rows inside the dialog are feasible without taint, with these precautions
- Create **one container frame of our own** with `CreateFrame("Frame", nil, EditModeSystemSettingsDialog)`. Give it a fixed width (about 330, to match extra buttons, `EditModeDialogs.xml:248`) and anchor its TOPLEFT to `EditModeSystemSettingsDialog.Buttons` BOTTOMLEFT (0, -12). Do **not** put it inside `Settings` or `Buttons`, because those need `layoutIndex`.
  - Because the dialog is a `ResizeLayoutFrame` that measures every shown child, **Blizzard's own `Layout()` will grow the dialog to include our container with no fields set** (`LayoutFrame.lua:495-523`).
  - Our container must not be a layout frame. Give it no `IsLayoutFrame` method and set none of the keys listed in hazard 2.
- Our container follows `Buttons`, because Blizzard re-anchors `Buttons` itself (`EditModeDialogs.lua:629-641`). It hides automatically with the dialog.
- **Hooks**, all post-hooks:
  - `hooksecurefunc(EditModeSystemSettingsDialog, "AttachToSystemFrame", fn)` gives the new selection, as `self.attachedToSystem` or the second argument.
  - `hooksecurefunc(EditModeSystemSettingsDialog, "UpdateDialog", fn)` refreshes our readout after any move, setting change or reset.
  - `EditModeSystemSettingsDialog:HookScript("OnHide", fn)` handles deselect.
  - Reading `attachedToSystem` and calling Blizzard getters (`GetSystemName`, `IsInDefaultPosition`, `GetPoint`) is fine.
- **Timing:** on the first attach, Blizzard's `Layout()` runs before our hook. Keep the container **shown, at its final size, from the start** (it is invisible while the dialog is hidden) so Blizzard's `Layout()` already counts it.
  - If our container's height changes (the "More" row), don't call `Layout()`. Resize the dialog directly with `EditModeSystemSettingsDialog:SetHeight(current + delta)`. That is a C-side size call with no Lua field writes, and Blizzard's next `Layout()` will produce the same size.
- **Space:** the dialog is clamped to the screen (`EditModeDialogs.xml:254`). Action Bar dialogs already have 9 settings and 4 buttons. The "More" toggle (DESIGN §7.3) will be needed there. Check heights in game at UI scale 1.0 on a 1080p screen.

**For us:** build `Dialog.lua` from the three hooks above and a single container parented to the dialog with no Blizzard keys. Use only visual templates, never `EditModeSetting*Template`. Never call Blizzard's dialog methods.

**As built (step 1, `dialog-rows`):** `Dialog.lua` follows this verdict exactly. Below the dialog's buttons sit a divider (Blizzard's own `UI-FriendsFrame-OnlineDivider`) and two rows: **Anchor** ("Screen, top left", "Player Frame, bottom right", or "Default position" for a frame in one of Blizzard's containers) and **Position** ("X 90   Y -45"). Both rows are read-only. `Position.lua` reads `GetPoint(1)` and `GetEffectiveScale()` (each in a `pcall`) and converts with §3's formula. Live `GetPoint` is used rather than `anchorInfo`, so bars Blizzard stacks in their default position show where they really are. The Y sign is WoW's (up is positive). Confirmed in game by Xpie (2026-12-22): it works, and `/console taintLog 1` stayed clean.

**As built (step 2, `placement`):** the Position row became two number boxes (Blizzard's `InputBoxTemplate`). Below it are two new rows: **Nudge**, with four of Blizzard's slider stepper arrows (`Minimal_SliderBar_Button_Left/Right`, turned to face up or down), and **Center** (Horizontal, Vertical, Both). That makes the container 150 px tall. Every move runs the `ProcessMovementKey` mirror in §2 (`Position.Move`). The target is worked out with `BreakFrameSnap`'s own formulas (`Position.Pinned`), so a frame always lands on a whole screen pixel: a nudge first rounds a fraction left by Blizzard's arrow keys, then adds 1 px (or 10 with Shift). Moves never run in combat: the controls turn off at `PLAYER_REGEN_DISABLED`, which comes before `InCombatLockdown` is true, and every move checks again. **Gotcha (found in game):** `SelectSystem` calls `AttachToSystemFrame` *before* it sets `isSelected = true` (`EditModeSystemTemplates.lua:852-860`). On the first refresh, `CanBeMoved()` (`isSelected and not isLocked`, `:882-884`) is still false, so the controls turn on from `not isLocked` alone.

---

## 2. Position save path

### Storage
- `C_EditMode.GetLayouts()` returns `{ layouts = { EditModeLayoutInfo… }, activeLayout = luaIndex }` (`Blizzard_APIDocumentationGenerated/EditModeManagerDocumentation.lua:60-67, 183-190`).
- Each `EditModeSystemInfo` has:
  - `system`
  - `systemIndex` (nilable)
  - `anchorInfo`: `{point, relativeTo` (a **frame name string**)`, relativePoint, offsetX, offsetY}`
  - optional `anchorInfo2`
  - `settings`: a list of `{setting, value}`
  - `isInDefaultPosition`

  (`EditModeManagerDocumentation.lua:150-161, 201-213`)
- In memory, `EditModeManagerFrame.layoutInfo.layouts` is the **preset layouts copied in first, followed by the saved layouts** (`EditModeManager.lua:1018-1020`).
- Each system frame holds a direct reference to its live table as `systemFrame.systemInfo`, plus a copy of the last saved state in `savedSystemInfo` (`EditModeSystemTemplates.lua:385-389`).

### How a drag gets saved
1. `OnDragStart`: if the frame is managed and in its default position, it calls `BreakFromFrameManager` (`SetParent(UIParent)`), then `ClearFrameSnap` and `StartMoving` (`EditModeSystemTemplates.lua:894-904`).
2. `OnDragStop`: `StopMovingOrSizing`, then magnetism if Snap is on (`EditModeMagnetismManager:ApplyMagnetism`, which may re-anchor to another system with `SnapToFrame`, `:770-776`), then `self:OnSystemPositionChange()` (`:906-917`).
3. `EditModeManagerFrame:OnSystemPositionChange(frame)` (`EditModeManager.lua:372-386`) calls `UpdateSystemAnchorInfo` (`:316-370`). That function:
   - reads `GetPoint(1)`; if there is no `relativeTo`, it re-anchors to UIParent and corrects Y (`:321-334`);
   - **multiplies the offsets by `frame:GetScale()`** (`:336-339`);
   - converts `relativeTo` to a name (`:258-270`);
   - compares with an epsilon of **0.1** (`:235-246`);
   - copies the result into `systemInfo.anchorInfo`, and likewise for point 2 into `anchorInfo2`;
   - sets `systemInfo.isInDefaultPosition = false` if anything changed (`:362-364`).

   If the anchor changed, `OnSystemPositionChange` then also runs:
   - `frame:SetHasActiveChanges(true)`, which enables the manager's Save and Revert buttons (`EditModeSystemTemplates.lua:437-443`; `EditModeManager.lua:272-281`);
   - `UpdateActionBarLayout`;
   - `ManageFramePositions` for managed frames;
   - `EditModeSystemSettingsDialog:UpdateDialog`.
4. Nothing reaches disk until the user clicks **Save**:
   - `SaveLayoutChanges` opens "save as new layout" for presets, otherwise calls `SaveLayouts` (`EditModeManager.lua:1662-1668`).
   - `SaveLayouts` calls `PrepareSystemsForSave`, then `C_EditMode.SaveLayouts(self.layoutInfo)`, then `ClearActiveChangesFlags`, then the `EditMode.SavedLayouts` event (`:1655-1660`).
   - **Leaving Edit Mode without saving reverts:** `ExitEditMode` calls `RevertAllChanges`, which calls `UpdateLayoutInfo(C_EditMode.GetLayouts())` (`:116-126, 1670-1674`).

### Blizzard's own keyboard nudge (the template for ours)
`ProcessMovementKey` (`EditModeSystemTemplates.lua:49-78`) does the following:
1. If the frame is managed and in its default position, calls `BreakFromFrameManager`.
2. If the frame is `PlayerCastingBarFrame`, turns off `LockToPlayerFrame`.
3. `ClearFrameSnap()`, then `StopMovingOrSizing()`.
4. **`BreakFrameSnap(dx, dy)`**:
   - re-anchors the frame to **`TOPLEFT` of UIParent**, or `TOPRIGHT`/`TOP` for frames with `alwaysUseTopRightAnchor`/`alwaysUseTopCenterAnchor` (`:737-768`). Arena frames use `TOPRIGHT` (`EditModeSystemTemplates.xml:111-112`).
   - The deltas are in the **frame's own coordinate units** (`offsetX = self:GetLeft()`, `:752-757`).
   - It then calls `self:OnSystemPositionChange()`. This is the frame's own method, so overrides such as the action bar art refresh run (`:955-960`).

### Reset to default
`EditModeSystemMixin:ResetToDefaultPosition` (`EditModeSystemTemplates.lua:311-319`):
- loads `anchorInfo` from the default preset (`EditModePresetLayoutManager:GetDefaultSystemAnchorInfo`, `Shared/EditModePresetLayoutsManager.lua:70-74`);
- clears `anchorInfo2`;
- sets `isInDefaultPosition = true`;
- runs `BreakSnappedFrames`, then `ApplySystemAnchor`, then `UpdateDialog`, then `SetHasActiveChanges(true)`.

`ObjectiveTrackerFrame` overrides it to also call `UpdateHeight` (`:2423-2426`).

### Applying
`ApplySystemAnchor` (`EditModeSystemTemplates.lua:350-383`):
- Managed frames in their default position go back to their container.
- Bottom and right action bars in their default position are positioned by `UpdateBottomActionBarPositions` and `UpdateRightActionBarPositions` (`EditModeManager.lua:641-726, 598-639`).
- Everything else gets `SetPoint(point, relativeTo, relativePoint, offsetX / scale, offsetY / scale)` (`:374-379`).

### What an addon must call to move a frame "as if dragged"
Mirror `ProcessMovementKey`, but with any delta:

```lua
-- out of combat only; frame = EditModeSystemSettingsDialog.attachedToSystem
if frame.isManagedFrame and frame:IsInDefaultPosition() then frame:BreakFromFrameManager() end
if frame == PlayerCastingBarFrame then
  EditModeManagerFrame:OnSystemSettingChange(frame, Enum.EditModeCastBarSetting.LockToPlayerFrame, 0)
end
frame:ClearFrameSnap(); frame:StopMovingOrSizing()
frame:BreakFrameSnap(dxFrameUnits, dyFrameUnits)   -- re-anchors TOPLEFT/UIParent and calls OnSystemPositionChange
```

For an absolute X/Y, compute the delta from the current `GetLeft`/`GetTop` in the frame's units. Edit Mode then marks the layout dirty, and the user saves with Blizzard's Save button. For reset, call `frame:ResetToDefaultPosition()`, or better, let the user press Blizzard's own button (see Decisions).

### Taint on this path (important)
Every call above runs **insecure**. That means these Blizzard fields are written by tainted code:
- `systemInfo.anchorInfo.*` and `systemInfo.isInDefaultPosition`;
- `systemFrame.hasActiveChanges`, `snappedToFrame`, `ignoreFramePositionManager`;
- `EditModeManagerFrame.hasActiveChanges` and `editModeSystemAnchorDirty` (`EditModeManager.lua:272-281, 1039-1041`; `EditModeSystemTemplates.lua:147-151, 341, 437-443`).

These are protected actions done from an insecure path:
- action bars get `ClearAllPoints`/`SetPoint`/`SetScale` (`EditModeManager.lua:619, 625-626, 694-706`);
- `BreakFromFrameManager` calls `SetParent` (`EditModeSystemTemplates.lua:343`);
- `ManageFramePositions` runs (`EditModeManager.lua:379`).

Out of combat they work. The **lingering** risk is what happens next:
1. On `PLAYER_REGEN_DISABLED`/`ENABLED`, every action bar runs `UpdateVisibility` (`Blizzard_ActionBar/Shared/ActionBar.lua:284-289, 339-373`). That calls `EditModeManagerFrame:UpdateActionBarLayout`, then `UpdateBottomActionBarPositions`. That reads `bar:IsInDefaultPosition()` (our tainted `isInDefaultPosition`) and then calls `ClearAllPoints`/`SetPoint` on the other bars (`EditModeManager.lua:692-706`).
2. If the read is tainted when combat begins, those calls fail with `ADDON_ACTION_BLOCKED`.

The tainted tables are replaced when Blizzard reloads layouts securely: a layout switch, `EDIT_MODE_LAYOUTS_UPDATED`, or a reload. Leaving Edit Mode also reloads them (`RevertAllChanges` → `C_EditMode.GetLayouts()`), but the exit path reads `HasActiveChanges()` first (`EditModeManager.lua:47-53`). So that exit is only clean if a secure **Save** reset that flag first (`SaveLayouts` → `SetHasActiveChanges(false)` on the secure path, `:1658, 1639`).

This is reasoning from the source plus the engine's taint rules. **Verify in game:**
1. Turn on `taintLog`.
2. Make a programmatic move, then Save, then exit Edit Mode.
3. Enter combat with a bar whose visibility is "In Combat".
4. Repeat without saving and with Edit Mode left open.

**For us:** `Position.lua` uses the `ProcessMovementKey` mirror above. Run it only when `not InCombatLockdown()`; refuse in combat with "Applies after combat" or a disabled control. Never write `systemInfo`/`anchorInfo` ourselves. Read positions with `frame:GetPoint(1)` and `frame.systemInfo.anchorInfo`, which are read-only.

**Fallback to test** (Edit Mode closed, unverified):
1. Edit our own copy from `C_EditMode.GetLayouts()`.
2. Call `C_EditMode.SaveLayouts(copy)`.
3. Call `C_EditMode.SetActiveLayout(active)` so Blizzard re-applies through its own `EDIT_MODE_LAYOUTS_UPDATED` handler (`EditModeManager.lua:192-202`).

It is unknown whether `SetActiveLayout` with the already active index fires the event (Blizzard skips that case itself, `:1552`). Verify in game.

---

## 3. Units and conversion

- **Stored offsets are in the units of the frame's parent coordinate space**, which is UIParent for almost every system. They are stored "as if the frame were at scale 1.0":
  - on save: `stored = GetPoint offset × frame:GetScale()` (`EditModeManager.lua:336-339`);
  - on apply: `SetPoint offset = stored ÷ frame:GetScale()` (`EditModeSystemTemplates.lua:374-379`);
  - `SetScaleOverride` rescales the live offsets by `oldScale / newScale` so the frame stays in place (`:117-136`).
- **Pixels:** `PixelUtil.GetPixelToUIUnitFactor() = 768 / physicalHeight`, and `numPixels = uiUnits × layoutScale / factor` (`Blizzard_SharedXML/PixelUtil.lua:3-14`).

**Formulas.** Let `H = select(2, GetPhysicalScreenSize())` and `P = frame:GetEffectiveScale() / frame:GetScale()`. `P` is the parent's effective scale, which equals `UIParent:GetEffectiveScale()` when the parent is UIParent.

```
px      = stored × P × H / 768
stored  = px × 768 / (H × P)
frameUnits (for SetPoint / BreakFrameSnap deltas) = px × 768 / (H × frame:GetEffectiveScale())
```

Worked examples:
- UI scale 0.64 at 1080p: P = 0.64, so 1 stored unit = 0.9 px and 1 px = 1.111 units.
- UI scale 0.71 at 1440p: 1 unit = 1.33125 px.
- UI scale 1.0 at 1080p: 1 unit = 1.40625 px.

Blizzard's arrow-key nudge moves 1 **frame unit**, which is `frame:GetEffectiveScale() × H/768` px. That is usually not a whole pixel.

**Frames with their own scale** (the `SetScale` calls that Edit Mode makes):

| Frame | Scale setting | Source |
|---|---|---|
| Unit frames | Frame Size | `EditModeSystemTemplates.lua:1649-1661` |
| Cast bar | Bar Size, divided by `PlayerFrame:GetScale()` when locked to the player frame | `:1959-1969` |
| Bags | Size | `:2613` |
| Durability | Size | `:2716` |
| Pet frame | Frame Size, divided by `PlayerFrame:GetScale()` while in the player's managed container | `:2734-2745` |
| Timer bars | Size | `:2786` |
| Swing timer | Scale | `:2819` |
| Vehicle seat | Size | `:2887` |
| Archaeology bar | Size | `:2933` |
| Group finder | Size | `:3863-3865` |
| Loss of control | Size | `:3905-3907` |
| Minimap | Size, via `SetEditModeScale` | `:1833-1835` |

**Action bars are different:**
- "Icon Size" does **not** scale the bar frame. It scales each button's `container`, plus the MainActionBar art through `EditModeSetScale` (`EditModeSystemTemplates.lua:1081-1101`; `Blizzard_ActionBar/Shared/MainActionBar.lua:104-112`).
- Right bars (MultiBarRight/Left) in their default position get an automatic `SetScale` to fit the screen height, and are reset to 1 once moved (`EditModeManager.lua:605-626`).

The formula above, using `P`, covers all of these.

**Other notes:**
- The 0.1 compare epsilon (`EditModeManager.lua:236`) is smaller than 1 px at every common scale, so a 1 px nudge always registers.
- Compute readouts from offsets, not `GetLeft()`, because the engine pixel-snaps the drawn edge.

**For us:** put the conversion in a pure function that takes `(stored, P, H)` and test it at UI scales 0.64, 0.71 and 1.0 (HANDOFF §6). Get `P` from the selected frame at runtime; don't assume UIParent.

---

## 4. Layouts

- **`EDIT_MODE_LAYOUTS_UPDATED`** has the payload `(layoutInfo: EditModeLayouts, reconcileLayouts: bool)` and is synchronous (`EditModeManagerDocumentation.lua:142-154`).
  - The payload's `layouts` contains **only saved layouts**. Blizzard copies in the presets afterwards (`EditModeManager.lua:1018-1020`).
  - Blizzard handles the event in `OnEvent` (`:192-202`).
  - It also re-reads layouts on `PLAYER_SPECIALIZATION_CHANGED` without the event (`:203-209`). Override layouts set and clear through `SetOverrideLayout`/`ClearOverrideLayout` (`:1508-1525`).
  - **One hook catches all of these:** `hooksecurefunc(EditModeManagerFrame, "UpdateLayoutInfo", fn)` (`:1010-1037`).
- **`activeLayout`** is a lua index into **presets followed by saved layouts**:
  - `GetActiveLayoutInfo()` returns `self.layoutInfo.layouts[self.layoutInfo.activeLayout]`, or the override layout if one is active (`:1527-1533`).
  - `SelectLayout(i)` calls `C_EditMode.SetActiveLayout(i)` with that combined index (`:1551-1557`).
  - Presets come first. New saved layouts start at `Enum.EditModePresetLayoutsMeta.NumValues + 1` (`:1580`).
  - Retail defines 3 presets: Modern=0, Classic=1, Gamepad=2 (`EMConstantsDoc:639-643`; Gamepad map at `Mainline/EditModePresetLayouts.lua:1267`). So Lua indices 1–3 are presets and 4 and up are saved layouts.
  - Active layout name: `EditModeManagerFrame:GetActiveLayoutInfo().layoutName`. This is a pure getter and safe to call.
- **Presets:**
  - Their names are the globals `LAYOUT_STYLE_MODERN`, `LAYOUT_STYLE_CLASSIC` and `LAYOUT_STYLE_GAMEPAD` (`Shared/EditModePresetLayoutsManager.lua:5-33`). These are localized GlobalStrings and not in this source; verify the enUS text ("Modern"/"Classic") in game.
  - Their `layoutType` is `Preset` (0); the other types are Account=1, Character=2 and Override=3 (`EMConstantsDoc:524`).
  - The dropdown shows them with `HUD_EDIT_MODE_PRESET_LAYOUT:format(name)` (`EditModeManager.lua:1382`).
  - Presets can't be saved: Save opens "save as new layout" (`:1662-1668`). They can't be renamed or deleted (`:1593, 1610`).
- **Identity:** a layout has **no stable ID**, only its `layoutName` and its position.
  - Names must be unique among the layouts the current character can see, presets included (`ValidateLayoutNameFromDialog`, `:1282-1301`).
  - Character layouts from two different characters can share a name.
  - Rename: `EditModeManagerFrame:RenameLayout(layoutIndex, newName)` (`:1607-1616`). Delete: `DeleteLayout(layoutIndex)` (`:1591-1598`). New or copied layouts: `MakeNewLayout(newLayoutInfo, layoutType, layoutName, isImported)` (`:1567-1589`).
  - Indices shift on delete.
  - The limit is 5 layouts per type (`EMConstantsDoc:1061`).
- **System key:** `system` (an `Enum.EditModeSystem` value) plus `systemIndex`, which is nil for single-instance systems (`EditModeManagerDocumentation.lua:205-206`; matched in `GetActiveLayoutSystemInfo`, `EditModeManager.lua:1535-1544`).
  - `Enum.EditModeSystem` (`EMConstantsDoc:745`): ActionBar=0, CastBar=1, Minimap=2, UnitFrame=3, EncounterBar=4, ExtraAbilities=5, AuraFrame=6, TalkingHeadFrame=7, ChatFrame=8, VehicleLeaveButton=9, LootFrame=10, HudTooltip=11, ObjectiveTracker=12, MicroMenu=13, Bags=14, StatusTrackingBar=15, DurabilityFrame=16, TimerBars=17, VehicleSeatIndicator=18, ArchaeologyBar=19, CooldownViewer=20, PersonalResourceDisplay=21, EncounterEvents=22, DamageMeter=23, RaidWarning=24, TotemActionBar=25, MainActionBarEndCap=26, GroupFinder=27, LossOfControl=28, SwingTimer=29, GamepadMainActionBar=30, GamepadInfoHud=31.
  - `EditModeActionBarSystemIndices` (`EMConstantsDoc:283`), with their frames:

    | Index | Name | Frame |
    |---|---|---|
    | 1 | MainBar | `MainActionBar` |
    | 2 | Bar2 | `MultiBarBottomLeft` |
    | 3 | Bar3 | `MultiBarBottomRight` |
    | 4 | RightBar1 | `MultiBarRight` |
    | 5 | RightBar2 | `MultiBarLeft` |
    | 6 | ExtraBar1 | `MultiBar5` |
    | 7 | ExtraBar2 | `MultiBar6` |
    | 8 | ExtraBar3 | `MultiBar7` |
    | 11 | StanceBar | `StanceBar` |
    | 12 | PetActionBar | `PetActionBar` |
    | 13 | PossessActionBar | `PossessActionBar` |

    Sources: `Blizzard_ActionBar/Shared/MultiActionBars.xml:57, 87, 117, 146, 175, 204, 233` and `Mainline/StanceBar.xml:27`, `PetActionBar.xml:49`, `PossessActionBar.xml:26`.
  - `EditModeUnitFrameSystemIndices` (`EMConstantsDoc:833`): Player=1, Target=2, Focus=3, Party=4, Raid=5, Boss=6, Arena=7, Pet=8.
  - Other indexed systems:
    - AuraFrame: Buff=1, Debuff=2, ExternalDefensives=3
    - CooldownViewer: Essential=1, Utility=2, BuffIcon=3, BuffBar=4
    - StatusTrackingBar: 1, 2
  - To find a frame from its key: `EditModeManagerFrame:GetRegisteredSystemFrame(system, index)` (`EditModeManager.lua:224-233`). It is read-only and safe.

**For us:** key `XpieUI_EditModeDB.layouts` by layout name, but use `"char:<Name-Realm>:<layoutName>"` for `layoutType == Character` so two characters' layouts don't collide. Hook `RenameLayout` to move our entry (cache index → name before the rename; the post-hook gets the new name) and `DeleteLayout` to drop it. Use `"<system>:<systemIndex or 0>"` as the `systemKey`. Re-apply strata from the `UpdateLayoutInfo` post-hook.

---

## 5. Chat frame (ChatFrame1)

### Global names in 12.1.7

| What | Global | Parent / position | Source |
|---|---|---|---|
| Button column | `ChatFrame1ButtonFrame` (`ChatFrame1.buttonFrame`) | ChatFrame1; side set by `FCF_SetButtonSide` | `Blizzard_ChatFrameBase/Mainline/FloatingChatFrame.xml:505-524` |
| Minimize (in column) | `ChatFrame1ButtonFrameMinimizeButton` | buttonFrame, TOP | same `:508-522` |
| Chat menu | `ChatFrameMenuButton` (DropdownButton) | `ChatFrame1ButtonFrame`, BOTTOM, strata MEDIUM | `FloatingChatFrame.xml:719-734` |
| Channels | `ChatFrameChannelButton` | `ChatFrame1ButtonFrame`, TOP, strata MEDIUM | `Blizzard_ChatFrame/Mainline/FloatingChatFrameVoiceChat.xml:4-23` |
| Voice deafen | `ChatFrameToggleVoiceDeafenButton` | **UIParent**, anchored below ChannelButton | `FloatingChatFrameVoiceChat.xml:24-28` |
| Voice mute | `ChatFrameToggleVoiceMuteButton` | **UIParent**, anchored below Deafen | `:29-33` |
| Text to speech | `TextToSpeechButtonFrame` (container, LOW strata, level 4), with child `TextToSpeechButton` | UIParent, auto-anchored by `ChatAlertFrame` | `Blizzard_ChatFrame/Shared/TextToSpeech.xml:3-41` |
| Social / quick join | `QuickJoinToastButton` (LOW strata, level 4, hidden in XML) | UIParent, auto-anchored by `ChatAlertFrame` | `Blizzard_QuickJoin/QuickJoinToast.xml:31` |
| Alert anchor | `ChatAlertFrame` | 27 above the top-left of `DEFAULT_CHAT_FRAME.buttonFrame` | `Blizzard_ChatFrameBase/Mainline/ChatAlertFrameMixin.lua:3-8`; `Blizzard_ChatFrame/Mainline/FloatingChatFrameAlertFrame.xml:4-11` |

### What re-shows or re-positions them
- **Channel, Deafen, Mute and TTS** are `PropertyButton`s. On their registered events, `UpdateVisibleState()` calls `SetShown(query())` (`Blizzard_SharedXML/PropertyBindingMixin.lua:5, 107-124`).
  - Channel: `VOICE_CHAT_CHANNEL_ACTIVATED/DEACTIVATED` (`Blizzard_ChatFrameBase/Mainline/ChannelFrameButtonMixin.lua:11-34`).
  - Deafen and Mute: shown only while `C_VoiceChat.IsLoggedIn()`; also `VOICE_CHAT_LOGIN/LOGOUT` (`Blizzard_VoiceToggleButton/VoiceToggleButton.lua:14-21`).
  - TTS: shown only while the `textToSpeech` CVar is on; also `CVAR_UPDATE` and `VARIABLES_LOADED` (`TextToSpeech.lua:18-28`).

  **These will re-show themselves.**
- **QuickJoinToastButton:** `InitMKB` calls `SetShown(not IngameFriendsListDisabled)` and `UninitMKB` hides it (`QuickJoinToast.lua:93-100`). It registers with `ChatAlertFrame` (`:16-17`).
- **TTS frame and QuickJoin:** `AlertFrameAutoAnchoredMixin:AdjustAnchors` re-anchors them when shown and skips them when hidden (`Blizzard_FrameXML/Mainline/AlertFrames.lua:57-74`).
- **Button column:** gamepad init and uninit hide and show it (`FloatingChatFrame.lua:166-172`). `FCF_FadeIn/OutChatFrame` change its **alpha** when the chat is undocked (`:1293-1296, 1327-1330`). `FCF_SetButtonSide` re-anchors it to the left or right of `ChatFrame1.Background`, and `FCF_UpdateButtonSide` flips the side using screen edges (`:1569-1614`).
- **`ChatFrameMenuButton`:** nothing in this source shows or hides it directly, so it follows its parent column. Its `OnShow` re-initializes the menu (`ChatFrameMenuButton.lua:188-190`).
- **Fullscreen frames:** `FCF_SetFullScreenFrame` / `FCF_ClearFullScreenFrame` reparent the TTS frame and QuickJoin, and toggle *enabled* (not shown) on Channel, TTS and QuickJoin (`FloatingChatFrame.lua:392-449`).

### Clamping
- `FloatingChatFrameTemplate` is `clampedToScreen="true"` (`FloatingChatFrame.xml:445`), and so is `EditModeSystemTemplate` (`Blizzard_EditMode/Shared/EditModeSystemTemplates.xml:4`). No Lua in the chat or Edit Mode folders calls `SetClampedToScreen` on ChatFrame1. **Unclamping is not undone by Blizzard code in this source.**
- **Insets are re-applied:**
  - `EditModeSystemMixin:UpdateClampOffsets` sets insets from the Selection frame's offsets (`EditModeSystemTemplates.lua:174-186`).
  - For chat, the Selection is TOPLEFT(-32, 60) to BOTTOMRIGHT(25, -32) (`EditModeSystemTemplates.xml:186-190`), which gives insets of about (-32, 25, 60, -32).
  - They are re-applied whenever `AnchorSelectionFrame` runs: in `UpdateSystem` (`:396`), on every setting change (`:414`), and in `HighlightSystem`, which runs on every Edit Mode enter (`:845`).
- ChatFrame1 is an Edit Mode system only when `GameRulesUtil.IsAnyChatControlledByEditMode()` is true. In that case it stays locked outside Edit Mode and `FCF_RestorePositionAndDimensions` skips it (`FloatingChatFrame.lua:360-390, 1411-1415`; `EditModeSystemTemplates.lua:2246-2261`).
- Chat width and height ranges are 250–800 and 120–800 (`FloatingChatFrame.xml:450-457`; `EditModeSettingDisplayInfo.lua:584-613`).
- None of the chat buttons inherit a secure template (`FloatingChatFrame.xml:719`, `FloatingChatFrameVoiceChat.xml`, `QuickJoinToast.xml:31` inherits `QuickKeybindButtonTemplate`). Verify with `/dump ChatFrameMenuButton:IsProtected()`.

**For us:**
- To hide a button, use `HookScript("OnShow", function(self) if hidden then self:Hide() end end)` plus an immediate `Hide()`. Do this on `ChatFrameMenuButton`, `ChatFrameChannelButton`, `ChatFrameToggleVoiceDeafenButton`, `ChatFrameToggleVoiceMuteButton`, `TextToSpeechButtonFrame`, `QuickJoinToastButton` and `ChatFrame1ButtonFrame`.
  - Don't reparent them, because Deafen and Mute anchor to the Channel button.
- To unclamp, call `ChatFrame1:SetClampedToScreen(false)`. Insets don't matter while unclamped, but for safety re-assert after `hooksecurefunc(ChatFrame1, "UpdateClampOffsets", …)`.
- To re-clamp, call `SetClampedToScreen(true)` followed by `ChatFrame1:UpdateClampOffsets()`.

**As built (step 4, `chat`):** `Chat.lua`. Account-wide, saved in `chat.hide[key]` / `chat.unclamped` (Core.lua's defaults).
- **Rows:** checkbox rows in the Chat Frame's own Edit Mode dialog (Xpie, 2026-12-22): six "Hide …" rows (the voice row covers Deafen and Mute; the column row is `ChatFrame1ButtonFrame`, which also holds the menu and channel buttons) and "Allow Off Screen", which is off until every button is hidden.
- **Hiding:** `HookScript("OnShow")` hides again any frame we hid. Only frames we hid are ever shown again by us.
- **Showing one again:** for the PropertyButtons (Channel, Deafen, Mute) we call Blizzard's `UpdateVisibleState()`, so voice buttons only come back when voice chat is on. It runs `SetShown(query())` on a frame that isn't protected and that no secure code reads (`PropertyBindingMixin.lua:107-124`). That's the one Blizzard mixin call here, judged safe on those grounds. The other frames get `Show()`. `TextToSpeechButtonFrame` is an always-shown `ContainedAlertFrame` container (`TextToSpeech.xml:3`); its button inside decides its own visibility.
- **Clamp:** `SetClampedToScreen(false)` only while every button is hidden and "Allow Off Screen" is on. Showing any button clears the setting and clamps again. No Lua in the Edit Mode or chat folders calls `SetClampedToScreen` (grep, 12.1.7), so nothing has to re-assert it. Re-applied at login and every loading screen (the `ENTERING_WORLD` message Strata.lua fires), and when Blizzard_QuickJoin / ChatFrame / VoiceToggleButton load.
- **In game to verify:** a chat frame saved partly off screen. Does it land there after `/reload`, or does the clamp at load pull it in before we unclamp?

**As built (step 4b, `chat-extras`; DESIGN §7.12):** `ChatExtras.lua`.
- **Width:** Edit Mode sets the chat's width in `EditModeChatFrameSystemMixin:UpdateSystemSettingWidth` from two composite settings, with the slider at 250–800 (`EditModeSystemTemplates.lua:2274-2290`; `EditModeSettingDisplayInfo.lua:584-597`). The frame's own `ResizeBounds` minimum is also 250 (`FloatingChatFrame.xml:450-457`). We never write Edit Mode's settings; we post-hook that method. While Blizzard's width is 250, we lower the resize minimum to 200 and `SetWidth` ours on top, saved per layout in the Strata-style entry (`width`). Blizzard's width above 250 wins, and the original resize limit comes back.
- **Class colors:** `ChatFrameUtil.ShouldColorChatByClass` reads the `chatClassColorOverride` CVar each time: "0" colors every channel, "1" none, anything else uses each chat type's `colorNameByClass` (`ChatFrameUtil.lua:895-911`). Options doesn't show it. We set "0", or the CVar's default ("per channel"), through `C_CVar.SetCVar`.
- **Timestamps:** Options > Social > Chat Timestamps is the `showTimestamps` CVar (`Blizzard_SettingsDefinitions_Frame/Social.lua:186-215`, not in our sparse clone: `git grep` it). It's read through Settings' CVar accessor, which asks the game each time (`Blizzard_Settings_Shared/Blizzard_Setting.lua:273-282`), so `C_CVar.SetCVar` leaves no Lua value of ours for chat code to read. That matters in 12.x, where chat messages carry secret values that tainted code can't handle. Never use `Settings.SetValue` from our code for this.
- **Edit box:** every chat window's `editBox` is anchored in XML only, TOPLEFT to the window's BOTTOMLEFT (-5, -2) and RIGHT to its `ScrollBar` (+8) (`FloatingChatFrame.xml:557-562`). No Lua re-anchors it (12.1.7, `git grep`; only the Communities and GM chat boxes are moved, and they're different frames). We anchor its bottom 2 above the window, so it lies over the tabs (Xpie, in game: the first try, 30 above, sat just over them). It covers them only while typing, when Blizzard raises it to DIALOG strata (tabs are MEDIUM; `ChatFrameEditBox.xml:3`, `ChatFrameEditBox.lua:574`, `FloatingChatFrame.xml:324`), and put Blizzard's anchors back when turned off. Whisper windows get it through a post-hook on `FCF_OpenTemporaryWindow`, looping `CHAT_FRAMES`.

**As built (step 4c, `hide-bars`; DESIGN §7.12b):** `HideBars.lua`.
- **What's hidden:** the Edit Mode system frames `MicroMenuContainer` (`Blizzard_MicroMenu/Mainline/MicroMenuContainer.xml:11`) and `BagsBar` (`Blizzard_MainMenuBarBagButtons/Mainline/MainMenuBarBagButtons.xml:12`). Neither uses a secure template. The micro menu itself (`MicroMenu`) is moved out of the container for vehicle and pet battle bars, then put back by `ResetMicroMenuPosition` (`Shared/MicroMenuContainer.lua:282-290`; `ActionBarController.lua:224`). So it still shows there, which is what we want.
- **Blizzard showing them:** gamepad init and uninit call `SetShown` on `MicroMenu` and `BagsBar` (`Blizzard_ActionBar/Shared/MainActionBar.lua:31-50`). Our `HookScript("OnShow")` hides them again. Only frames we hid are ever shown by us.
- **Edit Mode open:** a hidden one shows at half alpha so it can be selected. We post-hook `EditModeManagerFrame:EnterEditMode` / `ExitEditMode` (`EditModeManager.lua:98-125`) and read `editModeActive`.
- **Combat:** if a frame reports `IsProtected()` in combat, the change waits (`XpieUI:RunOutOfCombat`). In game: `/dump MicroMenuContainer:IsProtected(), BagsBar:IsProtected()`.

**As built (step 4e, `bar-mouseover`; DESIGN §7.12b):** `BarFade.lua`. It only calls `SetAlpha` on bars. Alpha isn't restricted on protected frames in combat, and no Blizzard script runs on it. Blizzard never sets a bar's own alpha (in `Blizzard_ActionBar` only button parts get `SetAlpha`), so the value is ours. Gryphons are `MainActionBar.EndCaps`, a child (`Mainline/MainActionBar.xml:92`), and fade with the bar; our bar art follows through `BarArt.SyncAlpha`. A bar is shown fully while:
- the mouse is over it (`bar:IsMouseOver()`; the global `MouseIsOver` is gone in 12.x, where calling it errored in game);
- its spell flyout is open (`SpellFlyout` is parented to the opening button: `Shared/SpellFlyout.lua:278`);
- something placeable is on the cursor (`GetCursorInfo`);
- Edit Mode is open.

One hidden frame of ours polls every 0.05 s, and only while some bar uses it.

**Also the minimap and the quest tracker:**
- The minimap's system frame is `MinimapCluster` (`Blizzard_Minimap/Mainline/Minimap.xml:3`), and the tracker's is `ObjectiveTrackerFrame` (`Blizzard_ObjectiveTracker/Blizzard_ObjectiveTracker.xml:3`).
- No Blizzard code sets either frame's own alpha. The tracker's Edit Mode Opacity runs `ObjectiveTrackerManager:SetOpacity` → `SetBackgroundAlpha`, which sets only `NineSlice` (`EditModeSystemTemplates.lua:2445-2447`; `Blizzard_ObjectiveTrackerContainer.lua:187-189`).
- Alpha doesn't change size, so the tracker's `OnSizeChanged` and `MarkDirty` taint path (step 4d) isn't touched. The quest item buttons fade with their parent; only alpha changes, and that's allowed in combat.
- **Micro Menu and Bag Bar** fade the same way (`MicroMenuContainer`, `BagsBar`; see step 4c). **Hide Minimap** hides `MinimapCluster`. Only the new player tutorial shows or hides it (`Blizzard_NewPlayerExperience/Blizzard_TutorialTutorials.lua:687-709`), and our OnShow hook covers that. Hide wins over mouseover: `BarFade.Get` is false while hidden, and each fade step starts from the frame's own `GetAlpha()`, so Hide's alpha changes never leave the fade stuck.
- **Minimap icons (in game, Xpie):** the map picture fades, but the icons (gathering nodes, fishing spots, objects, other blips) stay bright. The engine draws them and ignores alpha. 12.1.7 has no blip alpha or blip texture call: `MinimapFrameAPIDocumentation.lua` lists only the blob alpha and texture calls, `SetIconScale`, mask, zoom and ping. `SetIconScale` belongs to Edit Mode's Icon Size setting (`EditModeSystemTemplates.lua:1841-1844`), so we leave it alone.
  - **What we do:** once faded, we hide the inner `Minimap` frame, as Blizzard's Toggle Minimap binding does (`Blizzard_Minimap/Mainline/Minimap.lua:154-167`), and show it again as it fades in. Only a map we hid is shown again by us.
  - **Taint:** `Minimap` itself has no OnShow or OnHide. Its child `ExpansionLandingPageMinimapButton` does, and they only register and unregister EventRegistry callbacks for its pulse alerts (`Minimap.lua:1033-1045`); nothing protected. The same scripts already run when Hide Minimap hides `MinimapCluster`.

**Step 4d (quest tracker width) is dropped (Xpie, 2026-12-22: too risky). The findings, for the record:**
- **The layout:** `ObjectiveTrackerFrame` and every module are a fixed 260 (`Blizzard_ObjectiveTracker/Blizzard_ObjectiveTrackerContainer.xml:50`, `Blizzard_ObjectiveTrackerModule.xml:19, 80`). Modules anchor only on the left (`Blizzard_ObjectiveTrackerContainer.lua:100-108`), so the width has to be set on each of them too. Header art is a fixed-size atlas.
- **The risk:** the container's `OnSizeChanged` calls `MarkDirty`. That writes `self.dirty` and schedules the whole tracker update with `RunNextFrame` (`Blizzard_SharedXML/MixinUtil.lua:339-352`). If `OnSizeChanged` runs inside our `SetWidth` call, that write and the scheduled update would be ours: tainted. The tracker update positions the protected `QuestObjectiveItemButtonTemplate` buttons (`Blizzard_ObjectiveTrackerShared.lua:29`), the classic quest-item "action blocked" taint.
- **Unknown:** whether `OnSizeChanged` fires synchronously. Never tested.

---

## 6. Action Bar 1 art (retail)

- **Frame:** `MainActionBar` (system ActionBar, index MainBar).
  - It has a parent of UIParent, **no `frameStrata` attribute**, so it inherits UIParent's strata (verify in game, expected MEDIUM), and **`frameLevel="50"`** (`Blizzard_ActionBar/Mainline/MainActionBar.xml:29`).
  - Its default size is 454×35 (`:30`), and `manageEndCaps` is `MAIN_ACTION_BAR_MANAGE_END_CAPS`, which is `true` for retail (`:48`; `Blizzard_EditMode/Standard/EditModePresetLayoutConstants.lua:10`).
- **Border art:** the `MainActionBar.BorderArt` texture, atlas `UI-HUD-ActionBar-Frame`, at layer **BACKGROUND sublevel -3** on MainActionBar, extending -6/+6 and +4/-5 past the bar (`MainActionBar.xml:52-61`).
- **Dividers:** pooled `HorizontalDividerTemplate`/`VerticalDividerTemplate` NineSlice frames between buttons (`MainActionBar.xml:9-26`; `MainActionBar.lua:114-153`).
- **End caps:**
  - `MainActionBar.EndCaps` (template `MainMenuBarEndCaps`) is a child frame with **`frameLevel="100"`** (`MainActionBar.xml:92`).
  - It holds `LeftEndCap` and `RightEndCap` with `useParentLevel`, each 104.5×98, whose `Texture` is at **OVERLAY sublevel 5** (`Blizzard_ActionBar/Mainline/MainMenuBarEndCaps.xml:3-29`).
  - The atlas is gryphons for Alliance and wyverns for Horde. Neutral characters get no end caps (`Mainline/MainActionBarOverrides.lua:2-20`).
- **"Hide Bar Art" does hide all of it:**
  - `BorderArt:SetShown(not hide)`, then each button's `UpdateButtonArt`, then a refresh of dividers and end caps (`Blizzard_EditMode/Shared/EditModeSystemTemplates.lua:1116-1130, 1015-1029`).
  - `UpdateEndCaps(hideBarArt)` hides the caps (`MainActionBarOverrides.lua:2-20`; called from `MainActionBar.lua:14-17`).
  - Dividers aren't built when `hideBarArt` is set (`MainActionBar.lua:126`).
- **"Icon Size"** scales `BorderArt`, and scales `EndCaps` **down only** (`MainActionBar.lua:104-112`).
- **Retail has no separate end-cap Edit Mode system.** The `MainActionBarEndCap` system (26) and its "Hidden" setting exist only in the Camelot files (`Blizzard_ActionBar/Camelot/MainMenuBarEndCaps.xml:8-20`; `Blizzard_ActionBar.toc` loads `[Family]\MainMenuBarEndCaps.xml` for retail).
- **Other bars:**
  - `MultiBarBottomLeft`, `MultiBarBottomRight`, `MultiBarLeft`, `MultiBarRight` and `MultiBar5-7` have `frameStrata="MEDIUM"` and no `frameLevel` (`Shared/MultiActionBars.xml:45, 75, 105, 134, 163, 192, 221`).
  - `StanceBar`, `PetActionBar` and `PossessActionBar` use `frameLevel="70"` with `fixedFrameLevel` (`Mainline/StanceBar.xml:12`, `PetActionBar.xml:33`, `PossessActionBar.xml:13`).
  - Action button text overlays use `frameLevel="500"` (`Mainline/ActionButtonTemplate.xml:87`).
  - Every action bar's strata is forced back to `MEDIUM`, or `TOOLTIP` while you drag a spell, by `ActionBarMixin:UpdateFrameStrata` on each show and hide of the grid (`Shared/ActionBar.lua:169, 198-200`).
- **Overlap:**
  - The end caps reach outside the bar: the left cap's bottom-right corner is at (bar left + 9, bar bottom - 22), so the cap spans x from -95.5 to +9 and y from -22 to +76 relative to the bar's bottom-left (`MainMenuBarEndCaps.xml:10-12`).
  - Bar 2's default position is 5 above Bar 1 (`BOTTOM_ACTION_BARS_SPACER_Y = 5`, `Blizzard_EditMode/Standard/EditModePresetLayoutConstants.lua:27`), at the same width when both are 12 buttons. So the caps' inner 9 units sit over Bar 2's end buttons by geometry.
  - Because EndCaps (level 100) is above MultiBars (default levels, below 100), any bar moved over the gryphons is drawn **under** them, except for button text at level 500.
  - Whether the atlas has visible pixels in that 9-unit strip, and the actual runtime frame levels, need checking in game (`/fstack`, `/dump MultiBarBottomLeft:GetFrameLevel()`).

**As built (step 3, `strata`; DESIGN §7.9 folded step 5 in):** `Strata.lua`.
- **Only bars with a setting are touched.** Blizzard's own strata and level are read the first time we change a bar (or the end caps), and put back on Restore default or in a layout without a setting.
- **The spell-grid reset:** a post-hook on each bar's `UpdateFrameStrata` (`Shared/ActionBar.lua:198-200`) re-applies ours, but never while the bar is at TOOLTIP (Blizzard's raise while a spell is dragged).
- **Gryphons "Behind other bars":** `EndCaps:SetFrameStrata` goes one strata below the lowest action bar. A lower frame level was ruled out: Blizzard puts the Assisted Combat glow at `GetEndCapsFrameLevel() + 1` on load and on every `PLAYER_ENTERING_WORLD` (`Shared/ActionButton.lua:1984, 2007`; `Shared/MainActionBar.lua:155-157`), so a lower level would sink the glow under the buttons.
- **Layouts are followed with post-hooks on the manager.** `UpdateLayoutInfo` (login, switch, revert) re-applies. `RenameLayout` moves our entry, using the index→key list remembered before. `DeleteLayout` drops entries whose layout is gone. `CreateNewLayoutFromDialog` copies from `dialog:GetLayoutInfo()`, which still holds the *source* layout after Blizzard's `CopyTable` (`Shared/EditModeManager.lua:1253-1256`).
- **Combat:** all applying goes through `XpieUI:RunOutOfCombat` (tag `editmode.strata.all`). The note row says "Applies after combat" while something waits.
- **Still to check in game:** whether `MainActionBar.EndCaps` is protected; whether `SetFrameLevel` on a bar carries its buttons along; and whether the Action Bar dialog, now 2–3 rows taller, still fits.

**As built (step 6a, `bar-art`; DESIGN §7.10):** `BarArt.lua`.
- **Action bars measure their regions.** `ActionBarTemplate` inherits `ResizeLayoutFrame` (`Shared/ActionBarTemplate.xml:7`), and `GetLayoutChildren` adds children *and regions* (`Blizzard_SharedXML/LayoutFrame.lua:58-62`). That's why Blizzard's own BorderArt carries `ignoreInLayout`. Anything we added to a bar would resize it, unless we wrote `ignoreInLayout`, which secure code would then read: taint. So our border and dividers sit on **a frame of our own, parented to UIParent and anchored to the bar**. Its scale is the bar's effective scale times Icon Size (the button containers' scale, `EditModeSystemTemplates.lua:1081-1101`), and its strata, level and visibility follow the bar.
- **Re-sync points:** post-hook on the bar's `Layout` (Icon Size, padding, rows, orientation and button count all end there), `HookScript` OnShow and OnHide, and the `BARS_APPLIED` message after each strata apply.
- **Dividers:** our own `HorizontalDividerTemplate` / `VerticalDividerTemplate` frames, placed by Bar 1's rule (one row, padding at minimum, between shown buttons; `Shared/MainActionBar.lua:114-153`), and scaled back by 1/Icon Size because Bar 1's dividers aren't Icon-Size scaled.
- **Button slots:** the button art is picked by `UpdateButtonArt` from `self.bar.hideBarArt` (`Mainline/ActionButtonOverrides.lua:1-35`). `MainBarActionBarButtonTemplate`'s `showButtonArt` key isn't read in retail. We apply the "art shown" branch with widget calls only, out of combat. A post-hook on each button's `UpdateButtonArt` re-applies it. Turning the art off calls Blizzard's `UpdateButtonArt` to put its own back. Small buttons (Stance, Pet, Possess, 30 px) keep a 35×35 frame (`Shared/ActionButton.lua:1838-1844`).
- **For step 6b (padding 0):** `UpdateGridLayout` uses `math.max(self.minButtonPadding, self.buttonPadding)`, with `minButtonPadding = 2` set as a plain field in `ActionBarMixin:OnLoad` (`Shared/ActionBar.lua:5-6, 103`). Both are fields secure code reads during the bar's layout, so 0 can't come from writing them. See step 6b.

**For us (as first planned):** step 5 applies in retail.
- The narrowest lever is `MainActionBar.EndCaps:SetFrameLevel(n)`, moved below the other bars' level. Optionally also `MainActionBar.BorderArt:SetDrawLayer("BACKGROUND", -8)`, though that only matters within MainActionBar.
- `EndCaps` contains no secure buttons, but it is a child of MainActionBar. Check `/dump MainActionBar.EndCaps:IsProtected()` in combat before allowing it there.

---

## 7. Protected frames and combat

- **Explicitly protected:** `SecureFrameTemplate` is `protected="true"` (`Blizzard_FrameXML/SecureTemplatesBase.xml:4`). It is inherited by `SecureActionButtonTemplate` and `SecureUnitButtonTemplate` (`Blizzard_FrameXML/SecureTemplates.xml:4, 21`). These frames use them:
  - `PlayerFrame` (`Blizzard_UnitFrame/Mainline/PlayerFrame.xml:13`)
  - `TargetFrame` and `FocusFrame`, through `TargetFrameTemplate` (`TargetFrame.xml:52, 549, 572`)
  - Target-of-target (`:397`)
  - `PetFrame` (`PetFrame.xml:11`)
  - Party member frames (`PartyFrameTemplates.xml:9, 79`)
  - Compact raid and party unit frames (`Blizzard_UnitFrame/Shared/CompactUnitFrame.xml:3`)
  - Every action button (`Blizzard_ActionBar/Mainline/ActionButtonTemplate.xml:177`)
  - Stance, pet and possess buttons (`StanceBar.xml:3`, `PetActionBar.xml:3`, `PossessActionBar.xml:3`)
  - `SpellFlyout` (`Shared/SpellFlyout.xml:69`)
- **Containers of protected frames:** treat these as protected for `SetPoint`, `SetScale`, `SetParent`, `Show`/`Hide`, `SetFrameStrata` and `SetFrameLevel` in combat:
  - `MainActionBar` and `MultiBar*`
  - `StanceBar`, `PetActionBar`, `PossessActionBar`
  - `PartyFrame` (`Shared/PartyFrame.xml:3`)
  - `CompactRaidFrameContainer` (`Blizzard_CompactRaidFrames/Blizzard_CompactRaidFrameContainer.xml:3`)
  - `BossTargetFrameContainer` (`TargetFrame.xml:608`)
  - Extra action and zone ability frames, arena frames

  Verify each with `/dump F:IsProtected()`. The source doesn't set `protected` on these containers; the engine's anchor and parent rules decide.
- **Probably not protected** (no secure templates found): ChatFrame1, ObjectiveTrackerFrame, Minimap, buffs and debuffs, Bags, MicroMenu, status bars, TalkingHead, the cooldown viewer and damage meter. Verify in game.
- **Edit Mode does not refuse combat:**
  - `CanEnterEditMode` checks a game rule, NPE restriction, account settings and blocking frames, but **not combat** (`EditModeManager.lua:1730-1749`).
  - The Game Menu adds the button whenever `CanEnterEditMode()` is true (`Blizzard_GameMenu/Shared/GameMenuFrame.lua:233-234`, read from git, not checked out).
  - The only combat check in Blizzard_EditMode is `ClearSelectedSystem` (`EditModeManager.lua:763`).
  - What happens to protected frames when you drag them in combat is engine behavior. Verify in game.
- **Blizzard resets that matter for step 3:**
  - Action bars get `SetFrameStrata("MEDIUM"/"TOOLTIP")` in `UpdateFrameStrata` (`Shared/ActionBar.lua:198-200`).
  - `PlayerFrame`, `TargetFrame` and `PartyFrame` are `toplevel="true"`, so the engine raises their level when they're clicked (`PlayerFrame.xml:13`, `TargetFrame.xml:52`, `PartyFrame.xml:3`).
  - Chat tabs get `SetFrameStrata("MEDIUM")` (`FloatingChatFrame.lua:2306`).

**For us:**
- Every `SetFrameStrata`, `SetFrameLevel` or position call on a frame where `F:IsProtected()` is true must check `InCombatLockdown()` first. If in combat, queue it with `XpieUI:RunOutOfCombat` and show "Applies after combat".
- Post-hook `UpdateFrameStrata` on each action bar (`hooksecurefunc(bar, "UpdateFrameStrata", reapply)`) and queue the re-apply if in combat.
- Moves (§2) are out-of-combat only.

---

## 8. Objective Tracker and the settings inventory

### Objective Tracker
Frame `ObjectiveTrackerFrame`, LOW strata (`Blizzard_ObjectiveTracker/Blizzard_ObjectiveTracker.xml:3`). Its settings (`EditModeSettingDisplayInfo.lua:627-662`):
- **Height** 400–1000, step 10. Only shown when the tracker is **not** in its default position (`EditModeSystemTemplates.lua:2428-2438`). It is applied by `UpdateHeight`, which uses `max(editModeHeight or 800, contents)` (`Blizzard_ObjectiveTrackerContainer.lua:207-218`).
- **Opacity** 0–100% for the background alpha (`Blizzard_ObjectiveTrackerManager.lua:86-91`).
- **Text Size** 12–20. `ObjectiveTrackerManager:SetTextSize` **returns early outside 12–20** (`:93-107`). It sets `ObjectiveTrackerLineFont` to the font object `ObjectiveTrackerFont<n>` and `ObjectiveTrackerHeaderFont` to `ObjectiveTrackerFont<n+2>`.
- There is no scale setting.

Blizzard clamps stored values to the slider range for display (`DefaultSettingDisplayInfo:ClampValue`, `EditModeSettingDisplayInfo.lua:1595-1603`).

### All Edit Mode settings
Source: `Blizzard_EditMode/Shared/EditModeSettingDisplayInfo.lua`; the row order is the dialog order. Sliders are shown as min–max (step).

| System | Settings |
|---|---|
| Action Bar (`:36`) | Orientation (dd), **Rows/Columns 1–4**, **# Icons 6–12**, **Icon Size 50–200 (10) %**, **Icon Padding 2–10 (1)**, Visible (dd), Always Show Buttons, Hide Bar Art, Hide Bar Scrolling |
| Minimap (`:127`) | Header Underneath, Rotate, **Size 50–200 (10)**, **Icon Scale 50–200 (10)** |
| Cast Bar (`:169`) | **Bar Size 100–150 (10)**, Lock to Player Frame, Show Cast Time |
| Unit Frames (`:199`, filtered per frame) | Cast Bar Underneath, Use Larger Frame, Buffs on Top, Raid-Style Party, Party Background, Cast Bar on Side, Horizontal Layout, Grow Direction (dd), View Raid/Arena Size (dd), **Width 72–144 (2)**, **Height 36–72 (2)**, Group Display (dd), Sort By (dd), Horizontal Groups, Border, **Row Size 2–10**, **Frame Size 100–200 (5)**, Aura Organization (dd), **Opacity 50–100**, **Big Defensive 50–100 (5)**, **Buff Icon 50–200 (10)**, **Debuff Icon 50–200 (10)** |
| Aura Frame (`:464`) | Orientation, Wrap, Direction (dd), **Icon Size 50–200 (10)**, **Padding 5–15**, **Limit (Buffs) 2–32**, **Limit (Debuffs) 1–16**, **Opacity 50–100**, Visible (dd), Show Dispel Type |
| Chat Frame (`:580`) | **Width 250–800**, **Height 120–800** (composite hundreds/ones settings) |
| Objective Tracker (`:627`) | **Height 400–1000 (10)**, **Opacity 0–100**, **Text Size 12–20** |
| Micro Menu (`:664`) | Orientation, Order (dd), **Size 70–200 (5)** |
| Bags (`:703`) | Orientation, Direction (dd), **Size 75–200 (5)**, **Slot Padding 2–10** |
| Status Bars (`:752`) | **Size 50–130 (5)** |
| Durability (`:767`) | **Size 75–200 (5)** |
| Timer Bars (`:782`) | **Size 100–150 (10)** |
| Swing Timer (`:797`) | **Scale 50–200 (10)**, **Opacity 50–100**, **Width 213–852 (10)**, **Height 15–60**, Show Title, Show Time, Visibility (dd) |
| Vehicle Seat (`:880`) | **Size 50–100 (5)** |
| Archaeology Bar (`:895`) | **Size 100–200 (5)** |
| Cooldown Viewer (`:910`) | Orientation, **Icon Limit 1–20**, Direction (dd), **Icon Size 50–200 (10)**, **Padding 0–14**, **Bar Width 50–200**, **Opacity 50–100**, Visible, Bar Content (dd), Hide When Inactive, Show Timer, Show Tooltips |
| Personal Resource (`:1041`) | **Size 70–150 (10)**, **Bar Width 50–150 (10)**, **Health H 10–30**, **Power H 10–30**, **Padding 0–10**, **Opacity 50–100**, Visible (dd), 8 checkboxes |
| Encounter Events (`:1190`) | View, Orientation, Direction (dd), **Icon Size 50–200 (10)**, **Overall Size 50–200 (10)**, **Padding 0–20**, **Bar Width 50–200**, **BG Transparency 0–100**, **Transparency 50–100**, Visibility, Tooltip Anchor (dd), Flip, Spell Name, Timer |
| Damage Meter (`:1347`) | Style, Numbers (dd), **Width 200–600**, **Height 120–400**, **Bar Height 15–40**, **Padding 2–10**, **Transparency 50–100**, **BG Transparency 0–100**, **Text Size 50–150 (10)**, Visibility (dd), Spec Icon, Class Color |
| Group Finder (`:1514`) | **Size 50–150 (5)** |
| Loss of Control (`:1529`) | **Size 50–200 (10)** |
| No settings | Encounter Bar, Extra Abilities, Talking Head, Vehicle Leave, Loot, HUD Tooltip, Raid Warning, Totem Bar |

**For us:**
- This table seeds DESIGN §6's "Blizzard's settings today" column; Xpie still confirms in game which ones each frame shows.
- **Extended ranges must be applied on top of Blizzard's, not by writing out-of-range values into Edit Mode settings.** Blizzard clamps them for display, and in some cases rejects them, like the tracker's `SetTextSize`.
- For tracker text below 12, set fonts on `ObjectiveTrackerLineFont`/`ObjectiveTrackerHeaderFont` ourselves. Which font objects exist below `ObjectiveTrackerFont12` needs checking in game.
- An "overall scale" via `SetScale` on a system frame interacts with Edit Mode's scale math: `SetScaleOverride` keeps the position, and stored offsets are multiplied by scale (§3). Test save and reload after scaling.

---

## 9. Snapping and guide lines (DESIGN §8.13)

### How Edit Mode snaps (12.1.7)
- **The manager** is a plain global table, `EditModeMagnetismManager` (`Blizzard_EditMode/Shared/EditModeUtil.lua:112`). It keeps:
  - `magneticFrames`: the Edit Mode frames you can snap to (`RegisterFrame`/`UnregisterFrame`, `:141-147`);
  - `magneticGridLines = { horizontal = {}, vertical = {} }`, keyed by the grid's line textures, with each line's screen coordinate as the value (`RegisterGrid`/`UnregisterGrid`/`RegisterGridLine`, `:149-163`);
  - the screen's sides and center, from `UIParent:GetRect()` (`UpdateTopLevelParentPoints`, `:123-133`, run from a post-hook on `UpdateUIParentPosition`, `:114`);
  - `magnetismRange = 8`, compared as `distance * UIParent:GetEffectiveScale()` (`:119-121, 191-195`). That is 8 × H/768 screen pixels (11.25 px at 1080p).
- **Grid lines:** the grid exists only while Show Grid is on. `EditModeGridMixin:UpdateGrid` calls `RegisterGrid()` (a new, empty table each time), then each line's `SetupLine` calls `RegisterGridLine(self, vertical, offset)` (`EditModeManager.lua:1787-1834`; `EditModeTemplates.lua:178-188`). Hiding the grid calls `UnregisterGrid()` (`EditModeManager.lua:1777-1780`). The grid redraws on `DISPLAY_SIZE_CHANGED`, `UI_SCALE_CHANGED` and `UpdateUIParentPosition` (`:1769-1775`).
- **What a drop snaps to:** `GetMagneticFrameInfoOptions` (`EditModeUtil.lua:361-437`):
  - checks every eligible frame, plus UIParent;
  - for UIParent, `FindClosestGridLine` (`:245-297`) checks the screen's sides and center (`:205-224`), then every grid line, against the dragged frame's left, right and center (or top, bottom and center). It uses `GetScaledSelectionSides` and `GetScaledSelectionCenter`, the Selection frame's rect × the frame's scale (`EditModeSystemTemplates.lua:590-609`);
  - corner snaps come first; two grid or screen snaps (one each way) are both applied; otherwise the closer one wins (`GetMagneticFrameInfos`, `EditModeUtil.lua:444-463`).
- **The drop:** `EditModeSystemMixin:OnDragStop` (`EditModeSystemTemplates.lua:906-917`, reached from the Selection frame's `OnDragStop`, `:3403-3405`, `EditModeSystemTemplates.xml:29`) calls `ClearSnapPreviewFrame`, `StopMovingOrSizing`, then `ApplyMagnetism` if `IsSnapEnabled()`, then `OnSystemPositionChange`. `ApplyMagnetism` calls `SnapToFrame(info)`, which re-anchors the frame to `info.frame` (another Edit Mode frame, or UIParent for the grid and the screen) (`EditModeUtil.lua:465-472`; `EditModeSystemTemplates.lua:770-776`).
- **Preview lines:** while dragging, the manager's `OnUpdate` calls `RefreshSnapPreviewLines` (`EditModeManager.lua:84-87, 1116-1137`), which runs `GetMagneticFrameInfos` on the dragged frame and draws red `MagnetismPreviewLineTemplate` lines (`EditModeTemplates.xml:181-183`; `EditModeTemplates.lua:190-260`) in `MagnetismPreviewLinesContainer`, HIGH strata (`EditModeManager.xml:55-63`).

### Can our guides join it without taint? No.
Each way in needs a Blizzard table to hold our values, and secure code then reads them during a drop:
1. **Adding entries to `magneticGridLines.vertical`/`horizontal`**, directly or by calling `RegisterGridLine` from our code, writes Blizzard's table. The table also exists only while the grid is shown, and `UpdateGrid` replaces it on every redraw, so ours would vanish.
2. **Registering a frame of ours** with `RegisterFrame` writes `magneticFrames`. Eligibility then calls our frame's `GetFrameMagneticEligibility`, `GetScaledSelectionSides`, `IsToTheLeftOfFrame` and so on (`EditModeUtil.lua:165-185, 376-414`). These would be our functions, run inside the secure drop.
3. **Either way**, `OnDragStop` reads a value we wrote. The rest of the drop runs tainted: `SnapToFrame`'s `SetPoint`, then `OnSystemPositionChange`, then `UpdateActionBarLayout`, which calls `SetPoint`/`SetScale` on the action bars (§2, §7). That is the action-bar taint the project rules forbid.

### What we built instead (our own snap)
After Blizzard's drop is done, a frame dropped within range of a guide is moved onto it through **`Position.Move`**. This is the same path, and the same accepted risk, as typed X/Y and Nudge (DESIGN §7.4, §2 here). Details:
- **The hook:** `frame.Selection:HookScript("OnDragStop", …)` on each frame in `EditModeManagerFrame.registeredSystemFrames` (read only, `EditModeManager.lua:220-222`). It's hooked on every `EnterEditMode`, so systems registered later are covered; Edit Mode can't be entered in combat, so the hooks are added out of combat. A script hook runs after Blizzard's own handler, so Blizzard's drop (its magnetism and its save) has already run, untouched.
- **When it snaps:** only while
  - Edit Mode's own Snap is on (`IsSnapEnabled()`, a getter, `EditModeManager.lua:1099-1101`);
  - Show Guides and Snap to Guides are on;
  - the frame can move (`CanBeMoved`) and we're not in combat (`Position.CanMove`).
- **What snaps:** the frame's left, center or right to a vertical guide, and its top, middle or bottom to a horizontal one, each way separately, within Edit Mode's own range (8 × H/768 px). Mirrors count as guides.
  - Edges are measured from the frame itself (`GetLeft`/`GetRight`/`GetTop`, as `Position.Pinned` and `BreakFrameSnap` do), not the Selection rect. That way a guide's number is the frame's X/Y in our Position row.
- **Blizzard's snap wins.** If `ApplyMagnetism` snapped the frame to another Edit Mode frame (its first anchor isn't UIParent), we leave it, so it keeps following its partner. Grid and screen-edge snaps are anchored to UIParent, so a guide in range takes over from them.
- **Preview:** while dragging (a `HookScript("OnDragStart")`, then our own frame's `OnUpdate`), the guides it would snap to turn the preview's red. Known gap: during the drag we can't tell whether Blizzard will snap the frame to another frame instead, so a guide can show red for a drop that Blizzard's frame snap then keeps.
- **Taint:** no Blizzard table is written, and no method is replaced. The only Blizzard calls are the getters above plus `Position.Move`'s mirror of `ProcessMovementKey`, which runs insecure, exactly as a Nudge click does. **Verify in game** with the §2 tests (drag a bar onto a guide, Save, exit, then fight), as for typed X/Y.

**As built (§8.13 guides, branch `guides`):** `Guides.lua`.
- **Where they're managed:** the Edit Mode page in Options > AddOns, under a **Guides** header, built with Core's Settings lib. The rows:
  - Show Guides and Snap to Guides (both on by default);
  - Add Vertical Guide and Add Horizontal Guide (each adds a guide across the middle of the screen);
  - then, for each guide: **Guide N** (Vertical or Horizontal), and indented under it Position (a slider in screen pixels), Mirror, and Delete Guide N.
  - Up to 10 guides, in fixed slots. A slot's rows show only while it holds a guide. This uses Blizzard's `AddShownPredicate` and `SetParentInitializer` on the initializers Core returns (`Blizzard_Settings.lua:96-115`; `Blizzard_SettingControls.lua:139-150, 299-301`).
  - After Add or Delete we call `SettingsInbound.RepairDisplay()`, Blizzard's inbound call that has the panel re-check which rows show (`Blizzard_SettingsInbound.lua:59, 156-159, 259-260`; `Blizzard_SettingsList.lua:106-130`). A setting change does this by itself (`Blizzard_SettingsPanel.lua:785-798`).
- **Why not Edit Mode's main window:**
  - `EditModeManagerFrame` is a `ResizeLayoutFrame` that measures every shown child (`EditModeManager.xml:4-10`; `LayoutFrame.lua:495-536`).
  - Its account settings sit at a fixed `y = -160` under the grid row (`EditModeManager.xml:133-140`), so nothing can go "under the grid settings" without re-anchoring Blizzard's frames.
  - Save and Revert are anchored to its bottom (`:543-552`), and it re-lays itself out on show and on the expander (`EditModeManager.lua:128-137, 2931-2950`).
  - A growing list of guides there would need us to resize Blizzard's window as Dialog.lua does, with more moving parts, and none of it could be checked without the game.
  - Xpie had already put the other account-wide setting (fade while dragging) on our page for the same reason.
- **Positions:** a vertical guide's position is screen pixels from the screen's left edge; a horizontal one's is screen pixels from its top, negative going down. These are the same numbers as the Position row's X and Y (Position.lua), so a frame typed to X 300 sits on a guide at 300. The mirror is at `width − x` or `−height − y`.
- **Drawing:**
  - one texture per line on our own frame: a UIParent child at HIGH strata (as Blizzard's preview lines), which takes no mouse;
  - shown only while Edit Mode is open (post-hooks on `EnterEditMode`/`ExitEditMode`, `editModeActive`, as in HideBars.lua);
  - redrawn on `UI_SCALE_CHANGED` and `DISPLAY_SIZE_CHANGED`;
  - each line is one screen pixel wide; a mirror is drawn on the inner side of its spot, so the pair is symmetrical;
  - the color is a light blue of ours, chosen to stand apart from Blizzard's grid. `EDIT_MODE_GRID_LINE_COLOR` isn't in our sparse clone, so its value is unknown.
- **Saved:** account-wide, in `guides = { shown, snap, list = { [slot] = { axis, at, mirror } } }` (Core.lua's `DEFAULTS`; Core's DB fills it in for older saved data, so there's no schema bump).
- **To check in game:**
  - Can the Options page be opened while Edit Mode is open? If it can, guides show live as you edit them. If not, you edit them on the page, then open Edit Mode to see them.
  - Do lines land on whole pixels at UI scales 0.64 and 0.71?
  - Does the light blue read well over the grid?

---

## Decisions for Xpie

**Decided (Xpie, 2026-12-22), recorded in DESIGN §7.4–7.8:**
- **2:** build with the safeguards, but run the four taint tests first.
- **3:** option (a).
- **4:** typed X/Y is measured from the screen's top-left, and the readout names the current anchor.
- **5:** no hook. The resets stay separate: Blizzard's button resets position, and our "Restore default" resets strata and level.
- **6:** our rows are disabled on presets.
- **7:** name key with a character prefix, following rename, delete and copy.

The rest are findings to act on in their steps.

1. **Dialog rows: feasible without taint, with precautions (§1).** HANDOFF §7's stop condition is not triggered.
   - The rows are one container of ours, parented to the dialog, with no Blizzard layout keys and no Blizzard row templates.
   - They are driven by `hooksecurefunc` on `AttachToSystemFrame`/`UpdateDialog` plus `OnHide`.
   - We never call the dialog's own methods.
   - Confirm in step 1 with `taintLog`.
2. **Moving frames through Edit Mode's save path can't be done from addon code without tainting Edit Mode's in-memory state (§2).** This affects steps 2 and 3.
   - It works out of combat, using the same calls as Blizzard's arrow-key nudge.
   - The risk is an `ADDON_ACTION_BLOCKED` on action bars if combat starts after a programmatic move, before Blizzard's layouts are reloaded securely.
   - Proposal: allow moves out of combat only; recommend Save and exit; test the four cases in §2.
   - If the test shows blocked actions, the fallback (edit a copy, then `C_EditMode.SaveLayouts` + `SetActiveLayout`) only works while Edit Mode is closed, and that changes the UX. **This needs Xpie's call once tested.**
3. **Arrow keys already nudge in Blizzard's dialog** (1 / Shift 10 *frame units*, not pixels, `EditModeSystemTemplates.lua:49-93`). DESIGN §3's "arrow keys: 1 px / 10 px" would double-move.
   - Options:
     - (a) keep Blizzard's keys and make our on-screen arrow buttons do pixel steps;
     - (b) intercept keys ourselves, which means replacing the dialog's `OnKeyDown`, which is not "beside, not over".
   - Recommend (a).
4. **The anchor changes when moved.** Blizzard's nudge, and ours, re-anchor the frame to `TOPLEFT` of UIParent (`TOPRIGHT` for arena frames). Dragging with snap can anchor to another frame.
   - The X/Y readout should show the anchor point and relative frame.
   - Typed X/Y means "from UIParent's TOPLEFT" after the first edit.
5. **Reset:** Blizzard's "Reset To Default Position" button already sits in the same dialog. Proposal: hook each system frame's `ResetToDefaultPosition` to also reset our strata, and don't add a second Reset for position.
6. **Preset layouts (Modern/Classic) can't be saved**; Save forces "save as new layout". Decide whether our strata/level rows are disabled on presets, or stored under the preset's name anyway. Recommend disabling them, with a note pointing to Blizzard's "Copy Layout".
7. **Layout key:** HANDOFF §5 keys by layout name. Names have no stable ID, can be renamed, and character layouts on different characters can share a name. Proposal: name key, plus a character prefix for Character layouts, plus `RenameLayout`/`DeleteLayout` hooks. Copying a layout won't copy our extras unless we add a hook for it.
8. **Strata (step 3):** Blizzard resets action bar strata to MEDIUM whenever the spell grid shows or hides, and click-raises the `toplevel` unit frames. We need re-apply hooks (§7). Some resets happen in combat; those re-applies get queued.
9. **Action Bar 1 art exists in retail (§6), so step 5 is not skipped.** The end caps (level 100, OVERLAY) can draw over neighboring bars. The art option should lower `MainActionBar.EndCaps`' frame level. Check visibility and protection in game first.
10. **Objective Tracker:** there's no scale setting. Text below 12 is rejected by Blizzard's setter, so our extension has to set the font objects directly (§8).
11. **Edit Mode can be opened in combat** (no combat gate in source, §7). Our rows should show a disabled "Applies after combat" state rather than assume Edit Mode is closed in combat.
