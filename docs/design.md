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

## Order of a pass

Skill levels are not used: they rise quickly. Columns are in `SortKey` order (Heal 10,
Handle 20, ...), and the game breaks equal priorities by activity order
(`priority * 1000000 + index` in `UnitActivity:UpdateActivityPriority`), so equal ranks
are worked left to right.

1. **Preference** per managed survivor and group (`Scoring.preference`): Interested if any
   of the group's skills is, else Indifferent if any is, else Normal; Forbidden when all
   are. No skill (Deliver, Handle) → Normal. Impossible (`IsActivityAllowed`) and
   forbidden groups are left out.
   A specialist trait (`Scoring.trait_groups`, checked with `unit:HasTrait`) makes a group
   Interested unless it is Forbidden. Neurotic and Hardworking are left out: their bonus is
   the `Manipulation` body stat (general hand work speed), not the Handle column's
   Manipulation activity.
2. **Base rank** (`Scoring.base`): Heal 1 (Indifferent 2); Handle `handle_priority` (2) for
   everyone; Interested 2; critical 3;
   other 4; critical + Indifferent 5 (clamped to the lowest); other + Indifferent 0.
   Critical groups: `Config.critical_groups` = Heal, Handle, Construct, Cook, Deliver.
3. **Needs** raise groups by `need_boost`, except for Indifferent survivors.
4. **Rules** (`Code/Rules.lua`): Emelin → Cook, Ken → Scavenge. The character, matched by
   `unit.id` (the CharacterDef id; `Lua/Human.lua` sets `self.id = def.id`), gets it as
   their primary job and every other managed survivor gets 0. Applies only when the
   character is alive and can do the job. Later steps skip the group.
   **Linked groups** (`Config.linked_groups`, `"Harvest+Farm,Observe+Research"`;
   `Scoring.raise`): every step below assigns ranks through `raise`, which gives a group's
   linked partners the same rank when the survivor can do them, isn't Indifferent to them,
   and no rule owns them.
5. **Primary jobs** (`Scoring.choose_primaries`): one per survivor at 1; never Heal or a
   rule's group. Survivors with the fewest Interested groups choose first (those with none
   choose last). From Interested groups nobody holds as primary yet: the leftmost. With
   none (no likes, or all taken): a Normal group that uses a skill (not Handle or
   Deliver), preferring the one the fewest other survivors have at 1–2, then the fewest
   primaries, then leftmost. With none of those either: a liked group after all (fewest
   primaries, leftmost), else no primary. A survivor outside the mod with a group
   at 1 counts as that group's primary.
   A primary from Interested groups brings its family to 1 too (`Scoring.family`,
   `primary_family`): the survivor's other Interested groups sharing a skill with it, or
   linked to it by one of their specialist traits, except groups already another survivor's
   primary or family (they stay at their rank, 2 for Interested). Family members count as
   taken.
6. **Required jobs** (`Scoring.require`; before secondaries, so a required job given at 2
   is that survivor's secondary): each of `required_groups` (Cook, Farm, Ranch, Construct)
   needs someone at `required_priority` (2) or better, counting unmanaged
   survivors. If nobody has it, the managed survivor who minds it least (Interested,
   Normal, then Indifferent), then who already works a group sharing one of its skills at
   1–2, then with the fewest groups at 1–2, gets 2. Rule-owned groups are skipped.
   `stats().required` lists what was filled.
7. **Secondary jobs** (`Scoring.choose_secondaries`): a managed survivor with nothing at
   `secondary_priority` (2) in a skilled group (Heal and chores like Handle don't count)
   gets one Normal group that uses a skill (not Heal, a chore, their primary or a rule's
   group). Two rounds: first, those who can take a group sharing a skill with their
   primary that no other survivor has at 1; then the rest take the group the fewest other
   survivors have at 1–2. Ties go leftmost; each pick counts for the next.
8. **Coverage**: a group with nobody at `coverage_priority` (3) or better goes to the managed
   survivor with the fewest groups at that rank who isn't Indifferent to it.

Rules change only managed survivors. With per-survivor toggles,
an unmanaged survivor can still cook while Emelin is present; use *Manage every survivor*
to make "only" strict.

## When a pass runs

- Every `update_hours` game hours, and at the next 2 s tick after: `NewGame`,
  `GameStarted`, `NewMapLoaded`, `LoadGame`, `HumanInit` (an arrival),
  `PrioritiesDialogModeChanged`, mod options changing, a survivor's toggle being clicked,
  the game resetting a survivor's priorities, game time going backwards (another map),
  or the set of survivors changing.
- A pass with nobody to plan (main menu, before landing) doesn't start the timer.
- After changing a survivor, the mod calls `ObjModified(unit)`: the priorities panel only
  redraws a row then (`rfnSetActivityGroupPriority` doesn't call it).

## Simple Priorities

`PriorityUIModeToggled` is a GameVar (`Lua/UI/PrioritiesDialog.lua`), false in every new
game: the panel shows on/off only. On `NewGame` the mod sends
`NetSyncEvent("ToggleActivityPriorityMode", UIPlayer)` once (as the panel's button does),
when the crew exists. Loaded saves keep their mode. Option: `numbered_mode`.

## Outside changes

Every change to a group sends `ActivityPriorityChanged`. The mod sets `AP.applying` around
its own calls, so any other change to a managed survivor is someone else's: the player in
the priorities panel, or the game resetting a survivor (`rfnResetActivityPriorities`, e.g.
a new arrival). Either way the mod runs a pass at the next 2 s tick, which puts the
player's change back and plans the reset survivor. A managed survivor's priorities are the
mod's; to set them by hand, the player unchecks *Auto priorities*. (Earlier versions locked
a hand-changed cell instead; a leftover `unit.auto_priorities_locks` field in old saves is
ignored.)

## Checked in the running game

- The toggle shows in Other restrictions, checked by default, on new and arriving survivors.
- `ActivityPriorityChanged` fires inside `rfnSetActivityGroupPriority`, so the `applying`
  flag catches the mod's own changes (145 passes, 332 changes, none mistaken for outside).
- New games switch to numbered priorities and are planned at once; the panel redraws.

## Not yet checked in the running game

- A change in the panel to a managed survivor is put back within a tick.
- The scale of `GetDisplayedResAmount("Food")` (assumed ×1000, so the default low-food
  threshold is 15 food per survivor).
- Calling `rfnSetActivityGroupPriority` directly (not through `NetSyncEvent("ObjFunc", ...)`
  as the panel does) is fine in single player; the SAD Framework already does this.
- The mod options show in the Mod Manager and send `ApplyModOptions`.

## Ideas for later

- More needs: a broken building (Construct, for its Repair), idle research bench (Research).
- A non-critical job everyone is Indifferent to ends up off for everyone (nobody does it).
  Maybe keep one survivor on it at the lowest priority.
- A per-survivor "pinned" job that is always priority 1.
- A Workshop preview image at `Images/Preview.jpg`.
