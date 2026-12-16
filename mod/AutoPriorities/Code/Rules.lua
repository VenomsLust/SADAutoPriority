-- Auto Priorities: rules. Exceptions to the scoring, applied after skills and
-- needs and before coverage. Like everything else they change only managed
-- survivors, and never a group the player locked by hand.
--
-- Kinds:
--   only  { group, character }  When the character (unit.id, the CharacterDef
--         id) is in the colony and can do the job, they get priority 1 and every
--         other managed survivor gets it off (0). Coverage leaves the group alone.
--         If the character isn't there (or can't do it), the rule does nothing.
--   cap   { group, max }        Every managed survivor who can do the job gets it
--         at `max` or better (their score may still give them 1).
--
-- Each rule has a Config key (on/off) so it can be turned off in the mod options.

local AP = AutoPriorities
local U = AP.Util

local R = {}
AP.Rules = R

AP.Config.emelin_only_cook = AP.Config.emelin_only_cook ~= false
AP.Config.ken_only_scavenger = AP.Config.ken_only_scavenger ~= false
AP.Config.heal_all_capable = AP.Config.heal_all_capable ~= false

R.list = {
	{ id = "EmelinCooks", key = "emelin_only_cook", kind = "only", group = "Cook", character = "Emelin" },
	{ id = "KenScavenges", key = "ken_only_scavenger", kind = "only", group = "Scavenge", character = "Ken" },
	{ id = "EveryoneHeals", key = "heal_all_capable", kind = "cap", group = "Heal", max = 2 },
}

-- The living survivor with this character id who can do the group, or nil.
function R.specialist(survivors, character, group)
	for _, s in ipairs(survivors) do
		if U.alive(s) and U.field(s, "id") == character and AP.Scoring.can_do(s, group)
			and AP.Scoring.score(s, group) ~= "forbidden" then
			return s
		end
	end
end

local function find_group(groups, id)
	for _, g in ipairs(groups) do
		if g.id == id then return g end
	end
end

-- Changes the plan in place. Returns the groups coverage must leave alone
-- ({ [group_id] = true }) and the ids of the rules that applied.
function R.apply(survivors, groups, plan)
	local owned, active = {}, {}
	for _, rule in ipairs(R.list) do
		local g = AP.Config[rule.key] and find_group(groups, rule.group)
		if g and rule.kind == "only" then
			local who = R.specialist(survivors, rule.character, g)
			if who then
				for s, p in pairs(plan) do
					if p[g.id] ~= nil then p[g.id] = (s == who) and 1 or 0 end
				end
				owned[g.id] = true
				active[#active + 1] = rule.id
			end
		elseif g and rule.kind == "cap" then
			local any = false
			for _, p in pairs(plan) do
				local v = p[g.id]
				if v and v > rule.max then p[g.id] = rule.max end
				if v then any = true end
			end
			if any then active[#active + 1] = rule.id end
		end
	end
	return owned, active
end
