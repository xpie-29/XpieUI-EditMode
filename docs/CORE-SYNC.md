# XpieUI-Core sync

Which XpieUI-Core version Edit Mode has caught up with. Core repo:
`C:\Users\xanec\Documents\Projects\XpieUI-Core` (github.com/xpie-29/XpieUI-Core).

Last reviewed core commit: `4e36d10` (core PR #34; Edit Mode's scaffold is built on this core)

## How to catch up

1. `sh tools/core-changes.sh` lists the core's new commits on main and the files they changed (exit 1: none).
2. Read them (and the core's `CHANGELOG.md`). For each: does Edit Mode use it, need to change for it (a raised
   API version, a renamed call), or still carry its own copy that can now go?
3. Do that work on a branch here, like any other change.
4. Update the commit above to the newest core commit reviewed, with a one-line note of what was adopted.

## Adopted from the core

- Scaffold (core `4e36d10`): `XpieUI:NewAddon` (Addon 3), Locale 1, Settings 2 (the page under XpieUI), the
  `/xui editmode` route, DB (defaults, `schemaVersion`), and the test harness.
