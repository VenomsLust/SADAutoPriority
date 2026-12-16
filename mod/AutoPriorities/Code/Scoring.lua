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

-- Specialist traits (Data/Trait.lua): a survivor with one counts as
-- Interested in these groups, whatever their skill inclination says (unless
-- the skill is Forbidden). Traits that block jobs (Clumsy, Hemophobia, Obtuse,
-- Pacifist) need nothing here: the game disallows those activities.
-- Note the game's own spelling of ExcquisiteCook.
S.trait_groups = {
	ImpeccableHealer = { "Heal" },
	MasterBuilder = { "Construct" },
	Engineer = { "Construct" },
	AvidCarpenter = { "Craft", "Construct" },
	AvidFarmer = { "Farm", "Harvest" },
	AvidTailor = { "Tailor" },
	ExcquisiteCook = { "Cook" },
	ExperiencedScavenger = { "Scavenge" },
	Prospector = { "Mine" },
	MasterHunter = { "Hunt" },
	Genius = { "Research" },
	AnimalTamer = { "Ranch" },
	-- In the game it only field-observes species on expeditions; the leaning
	-- toward science is what counts here.
	NaturalCuriosity = { "Observe", "Research" },
}

-- Does the survivor have a specialist trait for this group?
function S.trait_for(s, group_id)
	if not AP.Config.use_traits then return nil end
	for trait, groups in pairs(S.trait_groups) do
		for _, g in ipairs(groups) do
			if g == group_id and U.call(s, "HasTrait", trait) then return trait end
		end
	end
	return nil
end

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
-- is Interested or they have a specialist trait for it, else "Indifferent" if
-- any skill is, else "Normal"; "Forbidden" when every skill is. Groups without
-- a skill (Deliver, Handle) are Normal unless a trait says otherwise.
function S.preference(s, group)
	local pref = S.inclination_preference(s, group)
	if pref ~= "Forbidden" and pref ~= "Interested" and S.trait_for(s, group.id) then
		return "Interested"
	end
	return pref
end

function S.inclination_preference(s, group)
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
	-- Handle (rescuing, burying, carrying away, dismantling, pods) has no skill:
	-- everyone at handle_priority, second column, so first among the 2s.
	if group_id == "Handle" then return cl(cfg.handle_priority) end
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
-- Linked groups (Config.linked_groups, "Harvest+Farm,Observe+Research"): one job group in two
-- columns. Whatever rank one gets, the other gets too. { [gid] = { partners } }
function S.links()
	local out = {}
	for set in tostring(AP.Config.linked_groups or ""):gmatch("[^,]+") do
		local ids = {}
		for gid in set:gmatch("[^+%s]+") do ids[#ids + 1] = gid end
		for _, a in ipairs(ids) do
			out[a] = out[a] or {}
			for _, b in ipairs(ids) do
				if a ~= b then table.insert(out[a], b) end
			end
		end
	end
	return out
end

-- Sets survivor s to rank p in gid (if better than what they have) and does the
-- same for its linked partners they can do, aren't Indifferent to and that no
-- rule owns. Returns the partners raised.
function S.raise(s, gid, p, plan, prefs, owned)
	local mine = plan[s]
	local cur = mine[gid]
	if cur == nil or cur == 0 or p < cur then mine[gid] = p end
	local raised = {}
	for _, other in ipairs(S.current_links[gid] or {}) do
		local q = mine[other]
		if q ~= nil and not (owned and owned[other]) and prefs[s][other] ~= "Indifferent"
			and (q == 0 or p < q) then
			mine[other] = p
			raised[#raised + 1] = other
		end
	end
	return raised
end
S.current_links = {}

function S.plan(survivors, groups, needs)
	S.current_links = S.links()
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
	-- Required jobs before secondaries: a required job someone is given at 2
	-- counts as their secondary, rather than landing next to another 2.
	S.require(survivors, managed, groups, plan, prefs, owned)
	S.choose_secondaries(survivors, managed, groups, plan, prefs, owned)
	S.cover(survivors, managed, groups, plan, prefs, owned)
	return plan, rules, prefs
end

-- Gives each managed survivor one primary job at primary_priority. Survivors
-- with the fewest Interested jobs choose first; those with none choose last.
--   Interested jobs nobody else holds as primary: the leftmost.
--   No such job (none liked, or all taken): a Normal job that uses a skill (never a chore such as
--   Handle or Deliver, which everyone does anyway), preferring the one fewest
--   other survivors have at 1-2, then fewest primaries, then leftmost. With no
--   such job they get no primary.
-- Heal (already at the top) and rule-owned groups are skipped; `forced`
-- ({ [survivor] = group_id }) comes from rules.
--
-- A primary picked from Interested jobs brings its family along: the
-- survivor's other Interested jobs that share a skill with it (Harvest, Plant
-- and Ranch all use Farming) or come from the same specialist trait (Avid
-- Farmer: Plant and Harvest) also go to 1 (Config.primary_family), except jobs
-- already someone else's primary or family (they stay at 2). Equal
-- priorities are worked left to right, so the family is done in column order
-- right after Heal. Family members count as taken when spreading primaries.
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

	local skilled = {}
	for _, g in ipairs(groups) do skilled[g.id] = #S.group_skills(g) > 0 end

	local function candidates(s, want)
		local out = {}
		for _, g in ipairs(groups) do
			local p = plan[s][g.id]
			if g.id ~= "Heal" and not owned[g.id] and p and p > 0 and prefs[s][g.id] == want
				and (want == "Interested" or skilled[g.id]) then
				out[#out + 1] = g.id
			end
		end
		return out
	end

	-- How many survivors other than `me` have the group at 1-2 right now
	-- (planned for managed survivors, current for the rest).
	local function staffed(gid, me)
		local n = 0
		for _, o in ipairs(survivors) do
			if o ~= me and U.alive(o) then
				local p = plan[o] and plan[o][gid]
				if p == nil then p = U.current_priorities(o)[gid] end
				if type(p) == "number" and p > 0 and p <= 2 then n = n + 1 end
			end
		end
		return n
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
		-- Liked jobs nobody holds yet. When every liked job is already someone's
		-- primary, a fallback primary (below) beats doubling up; the liked jobs
		-- stay at their rank (2). Only with no fallback either do they double up.
		local liked = candidates(s, "Interested")
		local list = {}
		for _, gid in ipairs(liked) do
			if (taken[gid] or 0) == 0 then list[#list + 1] = gid end
		end
		local fallback = #list == 0
		if fallback then
			list = candidates(s, "Normal")
			if #list == 0 and #liked > 0 then list, fallback = liked, false end
		end
		local best, best_staff
		for _, gid in ipairs(list) do   -- column order: the first wins ties
			local t = taken[gid] or 0
			if fallback then
				local st = staffed(gid, s)
				if not best or st < best_staff or (st == best_staff and t < (taken[best] or 0)) then
					best, best_staff = gid, st
				end
			elseif not best or t < (taken[best] or 0) then
				best = gid
			end
		end
		AP.primaries[s] = best
		if best then
			-- What other survivors already hold as primary or family, before this
			-- survivor's own picks: their family doesn't double up on it.
			local before = {}
			for gid, n in pairs(taken) do before[gid] = n end
			local function give(gid)
				taken[gid] = (taken[gid] or 0) + 1
				for _, o in ipairs(S.raise(s, gid, cfg.primary_priority, plan, prefs, owned)) do
					taken[o] = (taken[o] or 0) + 1
				end
			end
			give(best)
			if not fallback and cfg.primary_family then
				for _, gid in ipairs(S.family(s, best, groups, plan, prefs, owned)) do
					if plan[s][gid] ~= cfg.primary_priority and (before[gid] or 0) == 0 then
						give(gid)
					end
				end
			end
		end
	end
end

-- Secondary jobs: a managed survivor with nothing at secondary_priority (2)
-- gets one job there, so they have something between their primary and the
-- generic 3s and 4s. Candidates are Normal groups that use a skill (not Heal,
-- chores such as Handle or Deliver, their primary, or a rule's group).
-- Two rounds, so a survivor early in the list can't take the job that suits a
-- later one: first everyone who can takes a job sharing a skill with their
-- primary (keeps Harvest, Plant and Ranch with one farmer) that nobody else has
-- at 1 (someone's primary already); then the rest take
-- the job fewest other survivors have at 1-2. Ties: leftmost. Each pick counts
-- for the next. AP.secondaries holds the picks (weak keys).
function S.choose_secondaries(survivors, managed, groups, plan, prefs, owned)
	AP.secondaries = setmetatable({}, { __mode = "k" })
	if not AP.Config.use_secondary then return end
	local want = AP.Config.secondary_priority
	local by_id = {}
	for _, g in ipairs(groups) do by_id[g.id] = g end
	local function staffed(gid, me)
		local n = 0
		for _, o in ipairs(survivors) do
			if o ~= me and U.alive(o) then
				local p = plan[o] and plan[o][gid]
				if p == nil then p = U.current_priorities(o)[gid] end
				if type(p) == "number" and p > 0 and p <= 2 then n = n + 1 end
			end
		end
		return n
	end
	local skilled = {}
	for _, g in ipairs(groups) do skilled[g.id] = #S.group_skills(g) > 0 end

	-- Who needs one: Heal and the chores (Handle at 2) don't count as a 2.
	local needers = {}
	for _, s in ipairs(managed) do
		local has = false
		for gid, p in pairs(plan[s]) do
			if p == want and gid ~= "Heal" and skilled[gid] then has = true end
		end
		if not has then needers[#needers + 1] = s end
	end

	-- Does anyone but `me` have the group at 1?
	local function someones_one(gid, me)
		for _, o in ipairs(survivors) do
			if o ~= me and U.alive(o) then
				local p = plan[o] and plan[o][gid]
				if p == nil then p = U.current_priorities(o)[gid] end
				if p == 1 then return true end
			end
		end
		return false
	end

	-- Best candidate for s; with kin_only, only groups sharing a primary skill
	-- that nobody else has at 1.
	local function pick(s, kin_only)
		local primary = AP.primaries[s]
		local pskills = {}
		for _, sk in ipairs(primary and by_id[primary] and S.group_skills(by_id[primary]) or {}) do
			pskills[sk] = true
		end
		local best, best_staff
		for _, g in ipairs(groups) do
			local p = plan[s][g.id]
			local skills = S.group_skills(g)
			if g.id ~= "Heal" and g.id ~= primary and not owned[g.id] and #skills > 0
				and p and p > want and prefs[s][g.id] == "Normal" then
				local kin = false
				for _, sk in ipairs(skills) do
					if pskills[sk] then kin = true end
				end
				if not kin_only or (kin and not someones_one(g.id, s)) then
					local st = staffed(g.id, s)
					if not best or st < best_staff then best, best_staff = g.id, st end
				end
			end
		end
		return best
	end

	for _, kin_only in ipairs({ true, false }) do
		for _, s in ipairs(needers) do
			if not AP.secondaries[s] then
				local best = pick(s, kin_only)
				if best then
					S.raise(s, best, want, plan, prefs, owned)
					AP.secondaries[s] = best
				end
			end
		end
	end
end

-- The survivor's other Interested groups that share a skill with `primary`,
-- or that a specialist trait of theirs links to it (column order).
function S.family(s, primary, groups, plan, prefs, owned)
	local by_id = {}
	for _, g in ipairs(groups) do by_id[g.id] = g end
	local skills = {}
	for _, sk in ipairs(by_id[primary] and S.group_skills(by_id[primary]) or {}) do skills[sk] = true end
	local linked = {}
	if AP.Config.use_traits then
		for trait, list in pairs(S.trait_groups) do
			local has_primary = false
			for _, gid in ipairs(list) do if gid == primary then has_primary = true end end
			if has_primary and U.call(s, "HasTrait", trait) then
				for _, gid in ipairs(list) do linked[gid] = true end
			end
		end
	end
	local out = {}
	for _, g in ipairs(groups) do
		local p = plan[s][g.id]
		if g.id ~= primary and g.id ~= "Heal" and not owned[g.id] and p and p > 0
			and prefs[s][g.id] == "Interested" then
			local share = linked[g.id] or false
			if not share then
				for _, sk in ipairs(S.group_skills(g)) do
					if skills[sk] then share = true end
				end
			end
			if share then out[#out + 1] = g.id end
		end
	end
	return out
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
				load[best] = load[best] + 1 + #S.raise(best, g.id, want, plan, prefs, skip)
			end
		end
	end
end

-- Required jobs, a second sweep: each group in Config.required_groups (Cook,
-- Farm (the panel's Plant), Ranch, Construct) needs someone at
-- required_priority (2) or better. When nobody has it, one managed survivor is
-- raised to it: someone who doesn't mind the job if possible (Interested, then
-- Normal; Indifferent only as a last resort), then someone who already works a
-- job using the same skill at that rank (keeps Harvest, Plant and Ranch with one
-- farmer), then the fewest jobs at that rank, then first in the list. Rule-owned groups (Emelin cooks) are skipped.
-- AP.required_filled lists the groups filled in the last pass.
function S.require(survivors, managed, groups, plan, prefs, skip)
	AP.required_filled = {}
	if not AP.Config.use_required then return end
	local want = AP.Config.required_priority
	local enough = U.numbered_mode() and want or U.lowest_priority()
	local required = {}
	for id in tostring(AP.Config.required_groups or ""):gmatch("[^,%s]+") do required[id] = true end
	local rank = { Interested = 1, Normal = 2, Indifferent = 3 }
	for _, g in ipairs(groups) do
		if required[g.id] and not (skip and skip[g.id]) then
			local covered = false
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
				local skills = {}
				for _, sk in ipairs(S.group_skills(g)) do skills[sk] = true end
				-- 0 when the survivor works another group with one of these skills at
				-- `want` or better, else 1 (lower is better).
				local function kin(s)
					for _, other in ipairs(groups) do
						local q = plan[s][other.id]
						if other.id ~= g.id and q and q > 0 and q <= want then
							for _, sk in ipairs(S.group_skills(other)) do
								if skills[sk] then return 0 end
							end
						end
					end
					return 1
				end
				local best, best_key
				for _, s in ipairs(managed) do
					local p, pref = plan[s][g.id], prefs[s][g.id]
					if p ~= nil then   -- not locked, impossible or forbidden
						local load = 0
						for _, q in pairs(plan[s]) do
							if q > 0 and q <= want then load = load + 1 end
						end
						local key = { rank[pref] or 2, kin(s), load }
						local better = not best
						if not better then
							for i = 1, 3 do
								if key[i] ~= best_key[i] then better = key[i] < best_key[i]; break end
							end
						end
						if better then best, best_key = s, key end
					end
				end
				if best then
					S.raise(best, g.id, want, plan, prefs, skip)
					AP.required_filled[#AP.required_filled + 1] = g.id
				end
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
