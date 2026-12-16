-- Auto Priorities: scoring. Skill levels rise quickly, so they don't decide
-- anything here. A survivor's priorities come from:
--   preference  their inclination for the group's skill: Interested, Normal,
--               Indifferent (doing it costs happiness) or Forbidden
--   critical    jobs that must always happen (Config.critical_groups); they
--               are never turned off, only put last
--   primary     one job per survivor at priority 1, spread across the colony
--   coverage    every group gets someone at Config.coverage_priority or better
--
-- Equal priorities are worked left to right in the priorities panel (the
-- game breaks ties by activity order), so Heal at 1 comes before a primary
-- job at 1, and Deliver is always the last of its rank.
--
-- Ranks (defaults):
--   1  primary job; Heal (2 if Indifferent to Healing)
--   2  other Interested jobs
--   3  critical jobs; coverage
--   4  other jobs
--   5  critical jobs they're Indifferent to
--   0  non-critical jobs they're Indifferent to (Config.indifferent_off)

local AP = AutoPriorities
local U = AP.Util

local S = {}
AP.Scoring = S

-- Primary job per survivor from the last pass (weak keys).
AP.primaries = AP.primaries or setmetatable({}, { __mode = "k" })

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
	if type(inc) == "table" then return inc.id or "Normal" end
	if type(inc) == "string" then return inc end
	return "Normal"
end

-- The survivor's preference for a group: "Interested" if any of its skills
-- is Interested, else "Indifferent" if any is, else "Normal"; "Forbidden"
-- when every skill is. Groups without a skill (Deliver, Handle) are Normal.
function S.preference(s, group)
	local skills = S.group_skills(group)
	if #skills == 0 then return "Normal" end
	local interested, indifferent, forbidden = false, false, 0
	for _, sk in ipairs(skills) do
		local inc = inclination_id(s, sk)
		if inc == "Interested" then interested = true
		elseif inc == "Indifferent" then indifferent = true
		elseif inc == "Forbidden" then forbidden = forbidden + 1 end
	end
	if interested then return "Interested" end
	if forbidden == #skills then return "Forbidden" end
	if indifferent then return "Indifferent" end
	return "Normal"
end

function S.critical_set()
	local set = {}
	for id in tostring(AP.Config.critical_groups or ""):gmatch("[^,%s]+") do set[id] = true end
	return set
end

-- Can the survivor do any activity of the group at all (age, traits, ...)?
function S.can_do(s, group)
	if type(U.field(s, "IsActivityAllowed")) ~= "function" then return true end
	for _, a in ipairs(group.activities) do
		if U.call(s, "IsActivityAllowed", a.id) then return true end
	end
	return false
end

-- The rank for a preference, before primaries, rules, needs and coverage.
function S.base(group_id, pref, critical, lowest)
	local cfg = AP.Config
	local function cl(p) return U.clamp(p, 1, lowest) end
	if group_id == "Heal" then
		return cl(pref == "Indifferent" and cfg.heal_indifferent_priority or cfg.heal_priority)
	end
	if pref == "Interested" then return cl(cfg.interested_priority) end
	if pref == "Indifferent" then
		if critical then return cl(cfg.critical_indifferent_priority) end
		return cfg.indifferent_off and 0 or lowest
	end
	return cl(critical and cfg.critical_priority or cfg.normal_priority)
end

-- The plan: { [survivor] = { [group_id] = priority } } for every managed
-- survivor, leaving out locked, impossible and forbidden groups.
--   survivors  all survivors (managed or not; others count for coverage)
--   groups     U.activity_groups() (column order)
--   needs      { [group_id] = levels } (Needs.lua), may be empty
-- Returns plan, the ids of the rules that applied, and the preferences
-- ({ [survivor] = { [group_id] = pref } }).
function S.plan(survivors, groups, needs)
	local lowest = U.lowest_priority()
	local critical = S.critical_set()
	local plan, prefs, managed = {}, {}, {}

	for _, s in ipairs(survivors) do
		if AP.managed(s) then
			managed[#managed + 1] = s
			local p_by, pref_by = {}, {}
			for _, g in ipairs(groups) do
				if not AP.is_locked(s, g.id) and S.can_do(s, g) then
					local pref = S.preference(s, g)
					if pref ~= "Forbidden" then
						local p = S.base(g.id, pref, critical[g.id], lowest)
						local boost = needs and needs[g.id]
						if boost and boost > 0 and p > 0 and pref ~= "Indifferent" then
							p = U.clamp(p - boost, 1, lowest)
						end
						p_by[g.id], pref_by[g.id] = p, pref
					end
				end
			end
			plan[s], prefs[s] = p_by, pref_by
		end
	end

	local owned, forced, rules = {}, {}, {}
	if AP.Rules then owned, forced, rules = AP.Rules.apply(survivors, groups, plan, prefs) end
	S.choose_primaries(survivors, managed, groups, plan, prefs, owned, forced)
	S.cover(survivors, managed, groups, plan, prefs, owned)
	return plan, rules, prefs
end

-- Gives each managed survivor one primary job at primary_priority: one of
-- their Interested jobs (else a Normal one), preferring a job nobody has as
-- primary yet, then the leftmost. Survivors with the fewest Interested jobs
-- choose first. Heal (already at the top) and rule-owned groups are skipped;
-- `forced` ({ [survivor] = group_id }) comes from rules.
function S.choose_primaries(survivors, managed, groups, plan, prefs, owned, forced)
	local cfg = AP.Config
	local taken = {}
	for k in pairs(AP.primaries) do AP.primaries[k] = nil end
	-- Someone outside the mod's control at 1 already counts as a primary.
	for _, s in ipairs(survivors) do
		if not plan[s] and U.alive(s) then
			for gid, p in pairs(U.current_priorities(s)) do
				if p == 1 then taken[gid] = (taken[gid] or 0) + 1 end
			end
		end
	end
	for s, gid in pairs(forced) do
		taken[gid] = (taken[gid] or 0) + 1
		AP.primaries[s] = gid
	end

	local function candidates(s, want)
		local out = {}
		for _, g in ipairs(groups) do
			local p = plan[s][g.id]
			if g.id ~= "Heal" and not owned[g.id] and p and p > 0 and prefs[s][g.id] == want then
				out[#out + 1] = g.id
			end
		end
		return out
	end

	local order = {}
	for i, s in ipairs(managed) do
		if not forced[s] then
			order[#order + 1] = { s = s, i = i, n = #candidates(s, "Interested") }
		end
	end
	-- Fewest Interested jobs first; survivors with none choose last.
	table.sort(order, function(a, b)
		local an, bn = a.n == 0 and 1e9 or a.n, b.n == 0 and 1e9 or b.n
		if an ~= bn then return an < bn end
		return a.i < b.i
	end)

	for _, o in ipairs(order) do
		local s = o.s
		local list = candidates(s, "Interested")
		if #list == 0 then list = candidates(s, "Normal") end
		local best
		for _, gid in ipairs(list) do   -- column order: the first wins ties
			if not best or (taken[gid] or 0) < (taken[best] or 0) then best = gid end
		end
		AP.primaries[s] = best
		if best then
			taken[best] = (taken[best] or 0) + 1
			plan[s][best] = cfg.primary_priority
		end
	end
end

-- Coverage: every group needs someone at coverage_priority or better. The
-- planned priorities count for managed survivors, the current ones for
-- everyone else (and for locked groups). When nobody covers a group, the
-- managed survivor with the fewest jobs at that rank who doesn't mind the job
-- (not Indifferent) is raised to it. In on/off mode any checked box covers.
-- Groups in `skip` (owned by a rule) are left alone.
function S.cover(survivors, managed, groups, plan, prefs, skip)
	local want = AP.Config.coverage_priority
	local enough = U.numbered_mode() and want or U.lowest_priority()
	local load = {}
	for _, s in ipairs(managed) do
		local n = 0
		for _, p in pairs(plan[s]) do
			if p > 0 and p <= want then n = n + 1 end
		end
		load[s] = n
	end
	for _, g in ipairs(groups) do
		local covered = skip and skip[g.id] or false
		if not covered then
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
		end
		if not covered then
			local best
			for _, s in ipairs(managed) do
				local p, pref = plan[s][g.id], prefs[s][g.id]
				if p and p > 0 and pref ~= "Indifferent" and (not best or load[s] < load[best]) then
					best = s
				end
			end
			if best then
				plan[best][g.id] = want
				load[best] = load[best] + 1
			end
		end
	end
end

-- On/off mode (the panel shows checkboxes): every job that isn't off is on,
-- at the game's default priority.
function S.to_on_off(p)
	if p > 0 then return S.default_priority() end
	return 0
end

-- The priority a checked box stands for (ActivityType.DefaultPriority, 3).
function S.default_priority()
	local at = U.global("ActivityType")
	local v = type(at) == "table" and U.field(at, "DefaultPriority")
	return type(v) == "number" and v or 3
end
