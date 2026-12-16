-- Auto Priorities: scoring. Turns each managed survivor's skills and
-- interests into a priority per activity group, applies colony needs, and
-- makes sure every group has someone on it.
--
-- Score for a group = the best, over the group's skills, of
--   skill level + interested_bonus (Interested) - indifferent_penalty (Indifferent)
-- Forbidden skills don't count; a group whose skills are all forbidden is left
-- to the game (it keeps such activities off). Groups with no skill (Deliver,
-- Handle) get Config.unskilled_priority.

local AP = AutoPriorities
local U = AP.Util

local S = {}
AP.Scoring = S

-- Score at or above each band -> priority 1, 2, 3, 4; below the last -> lowest.
S.bands = { 8, 6, 3, 1 }

-- The distinct skills a group's activities use (sorted).
function S.group_skills(group)
	local seen, out = {}, {}
	for _, a in ipairs(group.activities) do
		local sk = a.Skill
		if type(sk) == "string" and sk ~= "" and not seen[sk] then
			seen[sk] = true
			out[#out + 1] = sk
		end
	end
	table.sort(out)
	return out
end

local function inclination_id(s, skill)
	local inc = U.call(s, "GetSkillInclination", skill)
	if type(inc) == "table" then return inc.id end
	if type(inc) == "string" then return inc end
	return "Normal"
end

-- The survivor's score for a group: a number, false (no skill: unskilled
-- group) or "forbidden" (every skill forbidden).
function S.score(s, group)
	local skills = S.group_skills(group)
	if #skills == 0 then return false end
	local cfg = AP.Config
	local best
	for _, sk in ipairs(skills) do
		local inc = inclination_id(s, sk)
		if inc ~= "Forbidden" then
			local v = U.call(s, "GetSkillLevel", sk) or 0
			if inc == "Interested" then v = v + cfg.interested_bonus
			elseif inc == "Indifferent" then v = v - cfg.indifferent_penalty end
			if not best or v > best then best = v end
		end
	end
	return best or "forbidden"
end

-- Can the survivor do any activity of the group at all (age, traits, ...)?
function S.can_do(s, group)
	if type(U.field(s, "IsActivityAllowed")) ~= "function" then return true end
	for _, a in ipairs(group.activities) do
		if U.call(s, "IsActivityAllowed", a.id) then return true end
	end
	return false
end

function S.priority_for_score(score, lowest)
	for i, band in ipairs(S.bands) do
		if score >= band then return U.clamp(i, 1, lowest) end
	end
	return lowest
end

-- The plan: { [survivor] = { [group_id] = priority } } for every managed
-- survivor, leaving out locked and impossible groups.
--   survivors  all survivors (managed or not; others count for coverage)
--   groups     U.activity_groups()
--   needs      { [group_id] = levels } (Needs.lua), may be empty
function S.plan(survivors, groups, needs)
	local cfg = AP.Config
	local lowest = U.lowest_priority()
	local plan, scores = {}, {}
	local managed = {}

	for _, s in ipairs(survivors) do
		if AP.managed(s) then
			managed[#managed + 1] = s
			local p_by_group, sc_by_group = {}, {}
			for _, g in ipairs(groups) do
				if not AP.is_locked(s, g.id) and S.can_do(s, g) then
					local sc = S.score(s, g)
					if sc ~= "forbidden" then
						local p
						if sc == false then
							p = U.clamp(cfg.unskilled_priority, 1, lowest)
						else
							p = S.priority_for_score(sc, lowest)
						end
						local boost = needs and needs[g.id]
						-- Needs pull up only survivors who can do the job a bit.
						if boost and boost > 0 and (sc == false or sc >= 1) then
							p = U.clamp(p - boost, 1, lowest)
						end
						p_by_group[g.id] = p
						sc_by_group[g.id] = sc == false and 0 or sc
					end
				end
			end
			plan[s] = p_by_group
			scores[s] = sc_by_group
		end
	end

	local owned, rules = {}, {}
	if AP.Rules then owned, rules = AP.Rules.apply(survivors, groups, plan) end
	S.cover(survivors, managed, groups, plan, scores, owned)
	return plan, rules
end

-- Coverage: every group needs someone at coverage_priority or better. The
-- planned priorities count for managed survivors, the current ones for
-- everyone else (and for locked groups). When nobody covers a group, the
-- managed survivor with the best score for it is raised to coverage_priority.
-- In on/off mode any checked box covers a group. Groups in `skip` (owned by a
-- rule) are left alone.
function S.cover(survivors, managed, groups, plan, scores, skip)
	local want = AP.Config.coverage_priority
	local enough = want
	if not U.numbered_mode() then enough = U.lowest_priority() - 1 end
	for _, g in ipairs(groups) do
		local covered = skip and skip[g.id] or false
		for _, s in ipairs(survivors) do
			if U.alive(s) then
				local p = plan[s] and plan[s][g.id]
				if p == nil then p = U.current_priorities(s)[g.id] end
				if type(p) == "number" and p > 0 and p <= enough then
					covered = true
					break
				end
			end
		end
		if not covered then
			local best, best_score
			for _, s in ipairs(managed) do
				local sc = scores[s] and scores[s][g.id]
				if sc and (not best_score or sc > best_score) then
					best, best_score = s, sc
				end
			end
			if best then plan[best][g.id] = want end
		end
	end
end

-- On/off mode (the panel shows checkboxes): anything above the lowest
-- priority is on (the game's default priority), the lowest is off.
function S.to_on_off(p, lowest)
	if p > 0 and p < lowest then return S.default_priority() end
	return 0
end

-- The priority a checked box stands for (ActivityType.DefaultPriority, 3).
function S.default_priority()
	local at = U.global("ActivityType")
	local v = type(at) == "table" and U.field(at, "DefaultPriority")
	return type(v) == "number" and v or 3
end
