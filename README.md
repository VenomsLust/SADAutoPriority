# SAD Auto Priorities

**Auto Priorities**, a *Stranded: Alien Dawn* mod that sets survivors' work priorities for you.

## What it does

A per-survivor *Auto priorities* toggle in the character panel's Other restrictions, off
by default (or every survivor at once, through the mod options). For each managed survivor,
every few game hours:

| Step | What happens |
|---|---|
| Skills and interests | Each activity group gets a score: the survivor's best skill level for it, +3 if Interested, −3 if Indifferent. Score 8+ → priority 1, 6+ → 2, 3+ → 3, 1+ → 4, else the lowest. Groups with no skill (Deliver, Handle) get 3. |
| Colony needs | Someone badly hurt raises Heal; low food raises Cook and Harvest (one level, for survivors with some skill). |
| Rules | Exceptions, each with a mod option (all on by default): **Emelin** is the only cook (priority 1; Cook off for everyone else), **Ken** is the only scavenger, and everyone who can heal gets Heal at 1 or 2. A character rule applies only while that character is in the colony and can do the job. |
| Coverage | Every group gets at least one survivor at priority 2 or better: the best-scoring managed survivor is raised if nobody covers it. |
| Your changes win | A group you change by hand is locked for that survivor. Click their toggle to hand it back. |

In the panel's on/off (checkbox) mode, anything above the lowest priority is on.

Details and the game code it relies on: [docs/design.md](docs/design.md).

## Installing

Copy `mod/AutoPriorities` to `%APPDATA%\Stranded - Alien Dawn\Mods\AutoPriorities`,
then enable *Auto Priorities* in the game's Mod Manager.

## Layout

- `mod/AutoPriorities/Code/AutoPriorities.lua`: the core, loaded first. It owns the
  `AutoPriorities` table, settings, sandbox-safe helpers (`AutoPriorities.Util`), locks and
  the public API.
- `Code/Scoring.lua`: skills and interests → priorities, and coverage.
- `Code/Needs.lua`: colony needs (a list; add a need by appending to it).
- `Code/Rules.lua`: exceptions to the scoring (a list; `only` and `cap` rules).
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
