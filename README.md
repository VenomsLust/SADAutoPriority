# SAD Auto Priorities

**Auto Priorities** is a *Stranded: Alien Dawn* mod that sets your survivors' work
priorities for you, from what each of them likes, and spreads the colony's work so every
job has someone on it.

Every survivor gets an *Auto priorities* toggle in the character panel's
**Other restrictions**, checked by default. Uncheck it for anyone whose priorities you'd
rather set yourself.

## An example

A common starting crew, as the mod sets it:

| Survivor | Role | At 1 | At 2 |
|---|---|---|---|
| Emelin | Cook, builder | Cook | Construct |
| Hann | Hunter | Hunt | Cut, Scavenge, Mine |
| Laara | Farmer, crafter | Harvest, Plant | Craft |
| Rita | Rancher, scientist | Ranch | Harvest, Plant (backup), Observe, Research |

Everyone also has Heal at 1 and Handle at 2. Every other job has someone at 3 or better.

## How priorities are set

Skill levels rise quickly, so they don't count. What decides is each survivor's
**preference** for a job, from their skill inclinations:

- **Interested:** they like the job.
- **Normal:** they don't mind it.
- **Indifferent:** they lose happiness doing it.

Specialist traits count as liking a job too (see below).

Equal priorities are worked **left to right** in the priorities panel. So Heal at 1 comes
before anything else at 1, Handle is the first of the 2s, and Deliver is always last of
its rank.

### Starting ranks

| Priority | Jobs |
|---|---|
| 1 | Heal (2 for a survivor Indifferent to Healing) |
| 2 | Handle (rescuing, burying, hauling away: rare, but urgent); jobs they like |
| 3 | Critical jobs: Heal, Handle, Construct, Cook, Deliver |
| 4 | Everything else |
| 5 | Critical jobs they're Indifferent to: still on, done last |
| off | Other jobs they're Indifferent to |

### Then, in order

1. **Rules:** when **Emelin** is in the colony, Cook is her primary job and off for
   everyone else. The same goes for **Ken** and Scavenge.
2. **Primary job:** each survivor gets one job at 1, from the jobs they like that aren't
   already someone else's primary. Survivors with the fewest likes choose first.
   - **Family:** the primary brings along their other liked jobs of the same skill, or of
     the same specialist trait, also at 1. A farmer who likes Farming gets Harvest, Ranch
     and Plant. A job that's already someone else's stays at 2, so a second farmer takes
     the leftover job and backs up the rest.
   - **Fallback:** a survivor who likes nothing, or whose liked jobs are all taken, gets
     the least-staffed skilled job they don't mind instead. Their liked jobs stay at 2 as
     backup. Three survivors who only like science make one scientist and two others.
3. **Required jobs:** Cook, Plant, Ranch and Construct always have someone at 1 or 2. If
   nobody does, the job goes at 2 to someone who doesn't mind it. The mod prefers someone
   who already works the same skill, then whoever has the least on their plate.
4. **Secondary job:** a survivor with nothing at 2 (Heal and Handle don't count) gets one
   job they don't mind there. Survivors first take a job of their primary's skill that
   isn't someone else's primary (Research → Observe). Everyone left then takes the job
   fewest others are on.
5. **Coverage:** a job nobody has at 3 or better goes there for whoever has the fewest jobs
   at that rank and doesn't mind it.

The following apply throughout:

- **Linked jobs:** Harvest + Plant, and Observe + Research, are one job each, split over
  two columns. Whatever rank one gets, the other gets too.
- **Specialist traits:** the following traits count as liking a job.

  | Trait | Jobs |
  |---|---|
  | Master Builder, Engineer | Construct |
  | Avid Carpenter | Craft, Construct |
  | Avid Farmer | Plant, Harvest |
  | Avid Tailor | Tailor |
  | Exquisite Cook | Cook |
  | Impeccable Healer | Heal |
  | Experienced Scavenger | Scavenge |
  | Prospector | Mine |
  | Master Hunter | Hunt |
  | Animal Tamer | Ranch |
  | Genius | Research |
  | Natural Curiosity | Observe, Research |

- **Colony needs:** when food runs low, Cook and Harvest go up one level, except for
  survivors Indifferent to them. They drop back once stores recover.

## When it runs

The mod sets priorities again every 2 game hours (a mod option, 1–24). It also runs right
away:
- when a game starts or a save loads;
- when a survivor joins or dies;
- when you click someone's toggle, or change a managed survivor's priority by hand;
- when you switch priority modes;
- when the game resets priorities;
- when you change the mod's options.

A pass changes only what differs. Most passes change nothing unless food ran low or the
crew changed.

**Setting priorities by hand:** uncheck the survivor's *Auto priorities* toggle first. While
it's checked, their priorities are the mod's, and a change you make in the panel is put back
within a couple of seconds. Unchecked survivors are left alone, and the mod plans everyone
else around them: their 1s count as taken, and their jobs count toward coverage.

**Simple Priorities:** new games start in the panel's on/off mode, which hides the ranks,
so the mod switches a new game to numbered priorities once. Loaded saves keep the mode you
chose. In on/off mode, every job that isn't off is on.

## Mod options

| Option | Default |
|---|---|
| Manage every survivor (even those with the toggle unchecked) | off |
| Start new games with numbered priorities | on |
| Specialist traits count as interests | on |
| Secondary job for everyone | on |
| Required jobs always staffed | on |
| React to colony needs | on |
| Update every (game hours) | 2 |
| Handle priority (everyone) | 2 |
| Every job covered at | 3 |
| Emelin is the only cook | on |
| Ken is the only scavenger | on |
| Turn off disliked jobs | on |

## Installing

Copy `mod/AutoPriorities` to `%APPDATA%\Stranded - Alien Dawn\Mods\AutoPriorities`, then
enable *Auto Priorities* in the game's Mod Manager. It's safe to add to an existing save.

## For modders

| File | What it does |
|---|---|
| `mod/AutoPriorities/Code/AutoPriorities.lua` | The core, loaded first: settings (`AutoPriorities.Config`), sandbox-safe helpers (`AutoPriorities.Util`), mod options and the public API. |
| `Code/Scoring.lua` | Works out the plan, step by step as above. |
| `Code/Needs.lua` | Colony needs (a list; append to add one). |
| `Code/Rules.lua` | "Only this character does this job" rules (a list). |
| `Code/Apply.lua` | Applies the plan, puts back outside changes, and runs the loop. |

Other mods use the public API (`AutoPriorities.API == 2`):

- `describe()`
- `set(key, value)`: any `Config` setting, such as `linked_groups` or `required_groups`
- `set_toggle(unit, on)`
- `apply_soon()`

They find the table through `ModsLoaded` (the entry with `id == "AutoPriorities"`, then
`env.AutoPriorities`).

The Workshop preview is `mod/AutoPriorities/Images/Preview.jpg` (1024×1024, under Steam's
1 MB limit). Its full-size source is `art/preview-source.png`, which is not shipped.

[docs/design.md](docs/design.md) covers the details and the game code the mod relies on.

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
