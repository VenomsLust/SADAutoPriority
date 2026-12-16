# SAD Auto Priorities

**Auto Priorities**, a *Stranded: Alien Dawn* mod that sets survivors' work priorities for you.

## What it does

A per-survivor *Auto priorities* toggle in the character panel's Other restrictions,
checked by default; uncheck it for anyone you want to manage yourself. For each managed survivor,
every few game hours:

Skill levels rise quickly, so they don't count. Priorities come from each survivor's
**preferences** (their skill inclinations), which jobs are **critical**, and **coverage**.
Equal priorities are worked left to right in the priorities panel, so Heal at 1 is done
before a primary job at 1, and Deliver is always last of its rank.

| Priority | Jobs |
|---|---|
| 1 | Heal (2 if they're Indifferent to Healing), and the survivor's **primary job** |
| 2 | Other jobs they're Interested in; a secondary job for anyone with none |
| 3 | Critical jobs (Heal, Handle, Construct, Cook, Deliver), and coverage |
| 4 | Other jobs |
| 5 | Critical jobs they're Indifferent to: still on, done last |
| off | Non-critical jobs they're Indifferent to (they'd lose happiness doing them) |

- **Primary job:** one per survivor, from their Interested jobs that aren't already someone
  else's primary. Survivors with the fewest Interested jobs choose first. A survivor with no
  such job (none liked, or all taken) gets a Normal job that uses a skill (never a chore
  like Handle or Deliver), preferring one nobody else has at 1–2, and keeps their liked jobs
  at 2 as backup. So three survivors who only like science make one scientist and two others.
  Only with no such Normal job do they double up on a liked one.
- **Primary family:** a primary from liked jobs brings along the survivor's other liked jobs
  that share its skill (Harvest, Plant, Ranch: Farming) or specialist trait (Avid Carpenter:
  Craft, Construct), all at 1. Equal priorities are worked left to right, so they're done in
  column order right after Heal. A job that's already someone else's primary or family stays
  at 2, so a second farmer takes the leftover farming job and backs up the rest.
- **Specialist traits** (a mod option, on by default): a survivor with a job trait (Master
  Builder, Engineer, Avid Carpenter/Farmer/Tailor, Exquisite Cook, Impeccable Healer,
  Experienced Scavenger, Prospector, Master Hunter, Genius, Animal Tamer, and Natural
  Curiosity for Observe and Research) counts as
  Interested in that job.
- **Harvest and Plant, and Observe and Research, are one job group each:** whatever rank one gets (primary, secondary,
  coverage, required), the other gets too, unless the survivor can't do it or dislikes it.
  The left column is worked first. (`linked_groups`, default `Harvest+Farm,Observe+Research`.)
- **Handle at 2** for everyone (a mod option): rescuing and burying come first among the
  2s, being the second column. It doesn't count as anyone's secondary job.
- **Secondary job** (a mod option, on by default): a survivor with nothing at 2 gets one
  skilled job they're Normal toward at 2, in two rounds: first everyone who can takes one
  sharing their primary's skill (Harvest → Ranch, Research → Observe) that isn't someone
  else's primary; then the rest take
  the one fewest others are on. So list order can't give away a job that suits someone later.
- **Coverage:** a job nobody has at 3 or better goes to the survivor with the fewest jobs at
  that rank who doesn't mind it.
- **Required jobs** (filled right after primary jobs, before secondaries, so a required job
  at 2 counts as that survivor's secondary; a mod option, on by default): Cook, Plant, Ranch and
  Construct always have someone at 1 or 2. If nobody does, someone who doesn't mind the job
  gets it at 2 (someone who dislikes it only as a last resort), preferring a survivor who
  already works a job with the same skill (so Harvest, Plant and Ranch stay with one farmer),
  then the one with the fewest jobs at 1–2.
- **Colony needs:** low food raises Cook and Harvest one level (not for those Indifferent).
- **Rules** (each a mod option, on by default): when **Emelin** is in the colony, Cook is
  her primary job and off for everyone else; the same for **Ken** and Scavenge.
- **Your changes win:** a job you change by hand is locked for that survivor. Click their
  toggle to hand it back.

New games start in the panel's *Simple Priorities* (on/off) mode, which hides the ranks, so
the mod switches a new game to numbered priorities once (a mod option). Loaded saves keep
the mode you chose; in on/off mode every job that isn't off is on.

Details and the game code it relies on: [docs/design.md](docs/design.md).

## Installing

Copy `mod/AutoPriorities` to `%APPDATA%\Stranded - Alien Dawn\Mods\AutoPriorities`,
then enable *Auto Priorities* in the game's Mod Manager.

## Layout

- `mod/AutoPriorities/Code/AutoPriorities.lua`: the core, loaded first. It owns the
  `AutoPriorities` table, settings, sandbox-safe helpers (`AutoPriorities.Util`), locks and
  the public API.
- `Code/Scoring.lua`: preferences → priorities, primary jobs and coverage.
- `Code/Needs.lua`: colony needs (a list; add a need by appending to it).
- `Code/Rules.lua`: exceptions (a list of "only this character does this job" rules).
- `Code/Apply.lua`: sets the priorities, turns manual changes into locks, runs the loop.

Other mods use the public API (`AutoPriorities.API == 1`): `describe()`, `set(key, value)`,
`set_toggle(unit, on)`, `unlock(unit[, group])` and `apply_soon()`. They find the table
through `ModsLoaded` (the entry with `id == "AutoPriorities"`, then `env.AutoPriorities`).

## Tests

The tests run the mod's Lua (every code file, in `metadata.lua` order) in an embedded
Lua 5.4 inside a copy of the game's mod sandbox, with stubbed engine functions.

```powershell
python -m venv .venv
.venv\Scripts\pip install -e .[dev]
.venv\Scripts\python -m pytest
```

## License

MIT. See [LICENSE](LICENSE).
