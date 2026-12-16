-- Auto Priorities: colony needs. Each need checks the colony and, when it
-- applies, raises the priority of some activity groups by Config.need_boost
-- for survivors who don't mind them (see Scoring.plan). Heal needs no need:
-- it is always at the top.
--
-- To add a need: append { id =, groups = { ... }, check = function() ... end }
-- to AP.Needs.list. check() returns true when the need applies.

local AP = AutoPriorities
local U = AP.Util

local N = {}
AP.Needs = N

-- Stored food (all food resources, x1000) per survivor is low.
local function food_low()
	local p = U.player()
	local n = #U.survivors()
	if not p or n == 0 then return false end
	local amount = U.call(p, "GetDisplayedResAmount", "Food")
	if type(amount) ~= "number" then return false end
	return amount < AP.Config.low_food_per_survivor * n
end

N.list = {
	{ id = "LowFood", groups = { "Cook", "Harvest" }, check = food_low },
}

-- Needs that apply now: { [group_id] = levels }, and the ids of the needs.
function N.current()
	local boosts, active = {}, {}
	if not AP.Config.react_to_needs then return boosts, active end
	local level = AP.Config.need_boost
	for _, need in ipairs(N.list) do
		local ok, on = pcall(need.check)
		if ok and on then
			active[#active + 1] = need.id
			for _, g in ipairs(need.groups) do
				boosts[g] = (boosts[g] or 0) + level
			end
		end
	end
	return boosts, active
end
