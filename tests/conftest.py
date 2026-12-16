"""Loads the Auto Priorities mod into a sandboxed Lua env (see lua_sandbox.py)."""

import re
from pathlib import Path

import pytest

lupa = pytest.importorskip("lupa.lua54")

from lua_sandbox import ENGINE_STUBS, MOD_ENV  # noqa: E402

MOD = Path(__file__).resolve().parents[1] / "mod" / "AutoPriorities"

# A colony: the game's activity groups (a subset, real skills from
# Data/ActivityGroup.lua and Data/ActivityType.lua), survivors with skills and
# inclinations, and the priority methods from UnitActivity.lua.
COLONY = r"""
PriorityUIModeToggled = true
const = { HourDuration = 60000, MinHighestActivityPriorityValue = 5 }
ActivityType = { DefaultPriority = 3 }
OnMsg = {}
function Msg(name, ...) local f = OnMsg[name]; if f then f(...) end end

ActivityTypes = {
  Healing = { id = "Healing", Skill = "Healing" },
  Cooking = { id = "Cooking", Skill = "Cooking" },
  Harvesting = { id = "Harvesting", Skill = "Farming" },
  Construction = { id = "Construction", Skill = "Construction" },
  Repair = { id = "Repair" },
  Research = { id = "Research", Skill = "Intellectual" },
  Delivery = { id = "Delivery" },
  Scavenging = { id = "Scavenging", Skill = "Physical" },
}
ActivityGroups = {
  Heal = { SortKey = 10, Activities = { "Healing" } },
  Construct = { SortKey = 30, Activities = { "Repair", "Construction" } },
  Harvest = { SortKey = 50, Activities = { "Harvesting" } },
  Scavenge = { SortKey = 90, Activities = { "Scavenging" } },
  Cook = { SortKey = 110, Activities = { "Cooking" } },
  Research = { SortKey = 160, Activities = { "Research" } },
  Deliver = { SortKey = 170, Activities = { "Delivery" } },
}

local H = g_Classes.Human
H.UnitRestrictions = {}
function H:GetSkillLevel(skill) return self.skills[skill] or 0 end
function H:GetSkillInclination(skill) return { id = self.incl[skill] or "Normal" } end
function H:IsActivityAllowed(id) return not (self.cant or {})[id] end
function H:GetUnitHealthPercent() return self.hp or 100 end
function H:IsUnconscious() return false end
function H:IsDead() return false end
function H:GetUnscaledActivityGroupsPriorities() return self.prio end
function H:rfnSetActivityGroupPriority(g, p)
  self.prio[g] = p
  SetCalls[#SetCalls + 1] = self.Name .. ":" .. g .. "=" .. p
  Msg("ActivityPriorityChanged", self, g, p)
end
function H:rfnSetRestriction(id, v) self[id] = v end
function H:HasTrait(id) return (self.traits or {})[id] == true end
SetCalls = {}
Modified = {}
ModeToggles = 0
NetSyncEvents = {}
function NetSyncEvents.ToggleActivityPriorityMode(player)
  ModeToggles = ModeToggles + 1
  PriorityUIModeToggled = not PriorityUIModeToggled
  Msg("PrioritiesDialogModeChanged", PriorityUIModeToggled)
end
function NetSyncEvent(name, ...) local f = NetSyncEvents[name]; if f then f(...) end end
function ObjModified(o) Modified[#Modified + 1] = o.Name end

local function survivor(h, name, skills, incl)
  local prio = {}
  for g in pairs(ActivityGroups) do prio[g] = 3 end
  return make("Human", h, { Name = name, skills = skills, incl = incl or {}, prio = prio })
end
-- Preferences decide; skill levels are there to show they don't.
Medic = survivor(10, "Medic", { Healing = 9, Cooking = 2 }, { Healing = "Interested", Cooking = "Indifferent" })
Chef = survivor(11, "Chef", { Cooking = 5, Farming = 3 }, { Cooking = "Interested", Farming = "Interested" })
Builder = survivor(12, "Builder", { Construction = 7, Intellectual = 9 },
  { Construction = "Interested", Healing = "Forbidden", Intellectual = "Indifferent" })
FoodAmount = 1000000
UIPlayer = { labels = { Survivors = { Medic, Chef, Builder } },
  GetDisplayedResAmount = function(self, id) if id == "Food" then return FoodAmount end end }
"""


def code_files():
    """The code files in metadata.lua order (the game loads them in that order)."""
    meta = (MOD / "metadata.lua").read_text(encoding="utf-8")
    block = re.search(r"'code', \{(.*?)\}", meta, re.S).group(1)
    return re.findall(r'"([^"]+)"', block)


@pytest.fixture
def mod():
    """Returns a function scene -> (runtime, AutoPriorities table): runs the engine
    stubs, the colony and the given scene Lua, then loads every code file of the mod."""

    def load(scene=""):
        rt = lupa.LuaRuntime(unpack_returned_tuples=True)
        rt.execute(ENGINE_STUBS)
        rt.execute(MOD_ENV)
        env = rt.eval("MakeModEnv()")
        run = rt.eval("function(code, env, name) local f = assert(load(code, name, 't', env)); return f() end")
        rt.execute(COLONY)
        if scene:
            rt.execute(scene)
        for f in code_files():
            run((MOD / f).read_text(encoding="utf-8"), env, f)
        return rt, env.AutoPriorities

    return load


def prio(rt, unit):
    """A survivor's group priorities as a dict."""
    return dict(rt.globals()[unit].prio.items())
