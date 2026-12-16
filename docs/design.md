# Auto Priorities: design notes

## Game code it relies on (ModTools/Src)

| What | Where |
|---|---|
| `unit:rfnSetActivityGroupPriority(group, p)`: sets every activity of a group; 0 = off, 1 = highest. Sends `Msg("ActivityPriorityChanged", unit, group, p)`. | `CommonLua/Libs/Camp/UnitComponents/UnitActivity.lua:1093` |
| `unit:GetUnscaledActivityGroupsPriorities()`: current priority per group. | same file, `:1127` |
| `PriorityUIModeToggled`: true = numbered priorities, false = on/off checkboxes (on = `ActivityType.DefaultPriority`, 3). | same file; `Lua/UnitComponents/UnitActivity.lua` |
| Lowest priority: account option `LowestActivityPriority`, default `const.MinHighestActivityPriorityValue` (5). | `Lua/ProjectOptions.lua:399` |
| Skills: `GetSkillLevel(skill)`; `GetSkillInclination(skill).id` is Normal, Interested, Indifferent (max level 6) or Forbidden. | `CommonLua/Libs/Camp/UnitComponents/UnitSkill.lua`, `Data/SkillInclinationDef.lua` |
| Group → activities → skill. Handle and Deliver use no skill; Construct, Hunt and Ranch mix skilled and unskilled activities. | `Data/ActivityGroup.lua`, `Data/ActivityType.lua` |
| The game's own one-off auto-assign at game start (`FixActivityPrioritiesForUnits`): best-skilled survivor per group gets 3, others 0. | `UnitActivity.lua:1163`, called from `Lua/UnitComponents/UnitActivity.lua` |

## Manual-change detection

Every change to a group sends `ActivityPriorityChanged`. The mod sets `AP.applying` around
its own calls, so any other change to a managed survivor is someone else's: the player in
the priorities panel, or the game. The game changes *every* group at once when it resets a
survivor (`rfnResetActivityPriorities`, e.g. a new arrival), so a burst of 6 or more groups
for one survivor within one 2 s tick counts as a reset: it is replanned, not locked.

Locks live on the unit (`unit.auto_priorities_locks`), so they should be saved with it.

## Not yet checked in the running game

- The toggle shows in Other restrictions and the checkbox sets `unit.auto_priorities`
  (same mechanism as Advanced Combat, so likely fine).
- `ActivityPriorityChanged` fires synchronously inside `rfnSetActivityGroupPriority`, so
  the `applying` flag catches our own changes. (It is a plain `Msg`, so it should.)
- Locks survive save and load.
- The scale of `GetDisplayedResAmount("Food")` (assumed ×1000, so the default low-food
  threshold is 15 food per survivor).
- Calling `rfnSetActivityGroupPriority` directly (not through `NetSyncEvent("ObjFunc", ...)`
  as the panel does) is fine in single player; the SAD Framework already does this.
- The mod options show in the Mod Manager and send `ApplyModOptions`.

## Ideas for later

- More needs: fire (a Firefight group, if the game has one), a broken building (Repair),
  idle research bench (Research).
- A per-survivor "pinned" job that is always priority 1.
- Show locks in the priorities panel (e.g. a marker on locked cells).
- A Workshop preview image at `Images/Preview.jpg`.
