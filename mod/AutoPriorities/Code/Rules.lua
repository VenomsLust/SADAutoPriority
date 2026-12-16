-- Auto Priorities: rules. Exceptions applied after preferences and needs,
-- before primary jobs and coverage. Like everything else they change only
-- managed survivors, and never a group the player locked by hand.
--
-- An "only" rule { group, character }: when the character (unit.id, the
-- CharacterDef id) is in the colony and can do the job, it is their primary
-- job (priority 1) and every other managed survivor has it off (0), even a
-- critical job. Coverage and the other survivors' primaries leave the group
-- alone. If the character isn't there, or can't do it, the rule does nothing.
--
-- Each rule has a Config key (on/off) so it can be turned off in the mod options.

local AP = AutoPriorities
local U = AP.Util

local R = {}
AP.Rules = R

AP.Config.emelin_only_cook = AP.Config.emelin_only_cook ~= false
AP.Config.ken_only_scavenger = AP.Config.ken_only_scavenger ~= false

R.list = {
	{ id = "EmelinCooks", key = "emelin_only_cook", group = "Cook", character = "Emelin" },
	{ id = "KenScavenges", key = "ken_only_scavenger", group = "Scavenge", character = "Ken" },
}

-- The living survivor with this character id who can do the group, or nil.
function R.specialist(survivors, character, group)
	for _, s in ipairs(survivors) do
		if U.alive(s) and U.field(s, "id") == character and AP.Scoring.can_do(s, group)
			and AP.Scoring.preference(s, group) ~= "Forbidden" then
			return s
		end
	end
end

local function find_group(groups, id)
	for _, g in ipairs(groups) do
		if g.id == id then return g end
	end
end

-- Changes the plan in place. Returns the groups other steps must leave alone
-- ({ [group_id] = true }), forced primaries ({ [survivor] = group_id }) and
-- the ids of the rules that applied.
function R.apply(survivors, groups, plan)
	local owned, forced, active = {}, {}, {}
	for _, rule in ipairs(R.list) do
		local g = AP.Config[rule.key] and find_group(groups, rule.group)
		local who = g and R.specialist(survivors, rule.character, g)
		if who then
			for s, p in pairs(plan) do
				if p[g.id] ~= nil then
					if s == who then
						p[g.id] = AP.Config.primary_priority
						forced[s] = g.id
					else
						p[g.id] = 0
					end
				end
			end
			owned[g.id] = true
			active[#active + 1] = rule.id
		end
	end
	return owned, forced, active
end
