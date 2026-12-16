-- Auto Priorities: scoring. Works out the plan, { [survivor] = { [group_id] =
-- priority } }, for every managed survivor. Skill levels rise quickly, so they
-- decide nothing; what a survivor likes does. The steps of S.plan, in order:
--
--   base         a rank per group from the survivor's preference (below),
--                raised by colony needs (Needs.lua)
--   rules        Emelin cooks, Ken scavenges (Rules.lua)
--   primaries    one job per survivor at 1, spread across the colony, with
--                its family (their other liked jobs of the same skill)
--   required     Cook, Plant, Ranch and Construct get someone at 2 or better
--   secondaries  a survivor with no 2 gets one
--   coverage     every group gets someone at 3 or better
--
-- Linked groups (Harvest + Plant, Observe + Research) are one job in two
-- columns: every step gives both the same rank (S.raise).
--
-- Equal priorities are worked left to right in the priorities panel (the game
-- breaks ties by column), so Heal at 1 comes before a primary job at 1, Handle
-- is the first of the 2s and Deliver is always the last of its rank.
--
-- Base ranks (defaults, Config):
--   1  Heal (2 if Indifferent to Healing)
--   2  Handle; jobs they're Interested in
--   3  critical jobs (Config.critical_groups)
--   4  other jobs
--   5  critical jobs they're Indifferent to
--   0  other jobs they're Indifferent to (Config.indifferent_off)
-- Indifferent means doing the job costs the survivor happiness.

local AP = AutoPriorities
local U = AP.Util

local S = {}
AP.Scoring = S

-- What the last pass picked, for AP.stats (weak keys: survivors may go away).
AP.primaries = AP.primaries or setmetatable({}, { __mode = "k" })
AP.secondaries = AP.secondaries or setmetatable({}, { __mode = "k" })
AP.required_filled = AP.required_filled or {}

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

---------------------------------------------------------------- helpers

-- "a,b, c" -> { a = true, b = true, c = true }
local function id_set(list)
	local set = {}
	for id in tostring(list or ""):gmatch("[^,%s]+") do set[id] = true end
	return set
end

local function index_by_id(groups)
	local out = {}
	for _, g in ipairs(groups) do out[g.id] = g end
	return out
end

-- The distinct skills a group's activities use (sorted; cached on the group).
function S.group_skills(group)
	if group.skills then return group.skills end
	local seen, out = {}, {}
	for _, a in ipairs(group.activities) do
		local sk = a.Skill
		if type(sk) == "string" and sk ~= "" and not seen[sk] then
			seen[sk] = true
			out[#out + 1] = sk
		end
	end
	table.sort(out)
	group.skills = out
	return out
end

local function skill_set(group)
	local set = {}
	for _, sk in ipairs(group and S.group_skills(group) or {}) do set[sk] = true end
	return set
end

local function uses_any(group, skills)
	for _, sk in ipairs(S.group_skills(group)) do
		if skills[sk] then return true end
	end
	return false
end

-- A survivor's priority for a group: planned for managed survivors, current
-- for everyone else (and for groups the plan leaves out, such as locked ones).
local function priority_of(plan, s, gid)
	local p = plan[s] and plan[s][gid]
	if p == nil then p = U.current_priorities(s)[gid] end
	return p
end

-- How many living survivors other than `me` (nil: anyone) have the group at
-- a priority from 1 to `upto`.
local function holders(survivors, plan, gid, me, upto)
	local n = 0
	for _, o in ipairs(survivors) do
		if o ~= me and U.alive(o) then
			local p = priority_of(plan, o, gid)
			if type(p) == "number" and p > 0 and p <= upto then n = n + 1 end
		end
	end
	return n
end

-- How many of the survivor's planned groups are at a priority from 1 to `upto`.
local function load_of(row, upto)
	local n = 0
	for _, p in pairs(row) do
		if p > 0 and p <= upto then n = n + 1 end
	end
	return n
end

-- Compares two keys (arrays of numbers) in order: is `a` lower than `b`?
local function lower(a, b)
	for i = 1, #a do
		if a[i] ~= b[i] then return a[i] < b[i] end
	end
	return false
end

---------------------------------------------------------------- preferences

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

function S.critical_set() return id_set(AP.Config.critical_groups) end

-- Can the survivor do any activity of the group at all (age, traits, ...)?
function S.can_do(s, group)
	if type(U.field(s, "IsActivityAllowed")) ~= "function" then return true end
	for _, a in ipairs(group.activities) do
		if U.call(s, "IsActivityAllowed", a.id) then return true end
	end
	return false
end

-- The base rank for a preference (the table at the top of this file).
function S.base(group_id, pref, critical, lowest)
	local cfg = AP.Config
	local function cl(p) return U.clamp(p, 1, lowest) end
	if group_id == "Heal" then
		return cl(pref == "Indifferent" and cfg.heal_indifferent_priority or cfg.heal_priority)
	end
	-- Handle (rescuing, burying, carrying away, dismantling, pods) has no skill
	-- and comes in bursts: everyone at handle_priority.
	if group_id == "Handle" then return cl(cfg.handle_priority) end
	if pref == "Interested" then return cl(cfg.interested_priority) end
	if pref == "Indifferent" then
		if critical then return cl(cfg.critical_indifferent_priority) end
		return cfg.indifferent_off and 0 or lowest
	end
	return cl(critical and cfg.critical_priority or cfg.normal_priority)
end

---------------------------------------------------------------- linked groups

-- Config.linked_groups ("Harvest+Farm,Observe+Research"; Farm is the panel's
-- Plant) as { [group_id] = { partner ids } }.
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
S.current_links = {}   -- S.links() for the pass in progress

-- Sets survivor s to rank p in gid (if better than what they have) and does
-- the same for its linked partners they can do, aren't Indifferent to and that
-- no rule owns. Every step assigns ranks through this. Returns the partners
-- raised.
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

---------------------------------------------------------------- the plan

-- The plan for every managed survivor, leaving out locked, impossible and
-- forbidden groups (the game keeps what it has for those).
--   survivors  all survivors (the unmanaged count for spreading and coverage)
--   groups     U.activity_groups() (column order)
--   needs      { [group_id] = levels } (Needs.lua), may be empty
-- Returns the plan, the ids of the rules that applied, and the preferences
-- ({ [survivor] = { [group_id] = pref } }).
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
	if AP.Rules then owned, forced, rules = AP.Rules.apply(survivors, groups, plan) end
	S.choose_primaries(survivors, managed, groups, plan, prefs, owned, forced)
	-- Required jobs before secondaries: a required job someone is given at 2
	-- counts as their secondary, rather than landing next to another 2.
	S.require(survivors, managed, groups, plan, prefs, owned)
	S.choose_secondaries(survivors, managed, groups, plan, prefs, owned)
	S.cover(survivors, managed, groups, plan, prefs, owned)
	return plan, rules, prefs
end

---------------------------------------------------------------- primaries

-- Gives each managed survivor one primary job at primary_priority. Survivors
-- with the fewest Interested jobs choose first; those with none choose last.
--   Interested jobs nobody else holds as primary: the leftmost.
--   None (no likes, or all taken): a fallback, a Normal job that uses a skill
--   (never a chore such as Handle or Deliver, which everyone does anyway): the
--   one fewest other survivors have at 1-2, then fewest primaries, then the
--   leftmost. Their liked jobs stay at 2.
--   No fallback either: a liked job after all (fewest primaries, leftmost);
--   with no liked job, no primary.
-- Heal (already at the top) and rule-owned groups are skipped; `forced`
-- ({ [survivor] = group_id }) comes from rules. Someone outside the mod's
-- control at 1 counts as that group's primary.
--
-- A primary picked from liked jobs brings its family along (S.family,
-- Config.primary_family) at 1, except jobs already someone else's primary or
-- family (those stay at 2). Family members count as taken.
function S.choose_primaries(survivors, managed, groups, plan, prefs, owned, forced)
	local cfg = AP.Config
	local taken = {}
	local function take(gid) taken[gid] = (taken[gid] or 0) + 1 end
	for k in pairs(AP.primaries) do AP.primaries[k] = nil end
	for _, s in ipairs(survivors) do
		if not plan[s] and U.alive(s) then
			for gid, p in pairs(U.current_priorities(s)) do
				if p == 1 then take(gid) end
			end
		end
	end
	for s, gid in pairs(forced) do
		take(gid)
		AP.primaries[s] = gid
	end

	local function candidates(s, want)
		local out = {}
		for _, g in ipairs(groups) do
			local p = plan[s][g.id]
			if g.id ~= "Heal" and not owned[g.id] and p and p > 0 and prefs[s][g.id] == want
				and (want == "Interested" or #S.group_skills(g) > 0) then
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
	table.sort(order, function(a, b)
		local an, bn = a.n == 0 and 1e9 or a.n, b.n == 0 and 1e9 or b.n
		if an ~= bn then return an < bn end
		return a.i < b.i
	end)

	for _, o in ipairs(order) do
		local s = o.s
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
		local best, best_key
		for _, gid in ipairs(list) do   -- column order: the first wins ties
			local key = { fallback and holders(survivors, plan, gid, s, 2) or 0, taken[gid] or 0 }
			if not best or lower(key, best_key) then best, best_key = gid, key end
		end
		AP.primaries[s] = best
		if best then
			-- What others hold before this survivor's own picks.
			local before = {}
			for gid, n in pairs(taken) do before[gid] = n end
			local function give(gid)
				take(gid)
				for _, other in ipairs(S.raise(s, gid, cfg.primary_priority, plan, prefs, owned)) do
					take(other)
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

-- The survivor's other Interested groups that share a skill with `primary`
-- (Harvest, Plant and Ranch all use Farming), or that a specialist trait of
-- theirs links to it (Avid Carpenter: Craft and Construct). Column order.
function S.family(s, primary, groups, plan, prefs, owned)
	local skills = skill_set(index_by_id(groups)[primary])
	local by_trait = {}
	if AP.Config.use_traits then
		for trait, list in pairs(S.trait_groups) do
			local has_primary = false
			for _, gid in ipairs(list) do if gid == primary then has_primary = true end end
			if has_primary and U.call(s, "HasTrait", trait) then
				for _, gid in ipairs(list) do by_trait[gid] = true end
			end
		end
	end
	local out = {}
	for _, g in ipairs(groups) do
		local p = plan[s][g.id]
		if g.id ~= primary and g.id ~= "Heal" and not owned[g.id] and p and p > 0
			and prefs[s][g.id] == "Interested" and (by_trait[g.id] or uses_any(g, skills)) then
			out[#out + 1] = g.id
		end
	end
	return out
end

---------------------------------------------------------------- required jobs

-- Each group in Config.required_groups (Cook, Farm (the panel's Plant), Ranch,
-- Construct) needs someone at required_priority (2) or better. When nobody has
-- it, one managed survivor is raised to it: someone who doesn't mind the job
-- (Interested, then Normal; Indifferent only as a last resort), then someone
-- who already works a job of the same skill at that rank (keeps Harvest, Plant
-- and Ranch with one farmer), then the fewest jobs at that rank, then first in
-- the list. Rule-owned groups (Emelin cooks) are skipped. In on/off mode any
-- checked box counts. AP.required_filled lists the groups filled.
function S.require(survivors, managed, groups, plan, prefs, skip)
	AP.required_filled = {}
	if not AP.Config.use_required then return end
	local want = AP.Config.required_priority
	local enough = U.numbered_mode() and want or U.lowest_priority()
	local required = id_set(AP.Config.required_groups)
	local rank = { Interested = 1, Normal = 2, Indifferent = 3 }
	for _, g in ipairs(groups) do
		if required[g.id] and not (skip and skip[g.id])
			and holders(survivors, plan, g.id, nil, enough) == 0 then
			local skills = skill_set(g)
			-- 0 when s works another group of one of these skills at `want` or
			-- better, else 1.
			local function kin(s)
				for _, other in ipairs(groups) do
					local q = plan[s][other.id]
					if other.id ~= g.id and q and q > 0 and q <= want and uses_any(other, skills) then
						return 0
					end
				end
				return 1
			end
			local best, best_key
			for _, s in ipairs(managed) do
				if plan[s][g.id] ~= nil then   -- not locked, impossible or forbidden
					local key = { rank[prefs[s][g.id]] or 2, kin(s), load_of(plan[s], want) }
					if not best or lower(key, best_key) then best, best_key = s, key end
				end
			end
			if best then
				S.raise(best, g.id, want, plan, prefs, skip)
				AP.required_filled[#AP.required_filled + 1] = g.id
			end
		end
	end
end

---------------------------------------------------------------- secondaries

-- A managed survivor with nothing at secondary_priority (2) gets one job
-- there, so they have something between their primary and the generic 3s and
-- 4s. Heal and the chores (Handle at 2) don't count as a 2. Candidates are
-- Normal groups that use a skill (not Heal, their primary, a rule's group, or
-- a group already at 2 or better). Two rounds, so a survivor early in the list
-- can't take the job that suits a later one:
--   1. everyone who can takes a job sharing a skill with their primary that
--      nobody else has at 1 (keeps Harvest, Plant and Ranch with one farmer);
--   2. the rest take the job the fewest other survivors have at 1-2.
-- Ties go leftmost; each pick counts for the next. AP.secondaries holds them.
function S.choose_secondaries(survivors, managed, groups, plan, prefs, owned)
	AP.secondaries = setmetatable({}, { __mode = "k" })
	if not AP.Config.use_secondary then return end
	local want = AP.Config.secondary_priority
	local by_id = index_by_id(groups)

	local needers = {}
	for _, s in ipairs(managed) do
		local has = false
		for gid, p in pairs(plan[s]) do
			if p == want and gid ~= "Heal" and #S.group_skills(by_id[gid]) > 0 then has = true end
		end
		if not has then needers[#needers + 1] = s end
	end

	-- The best candidate for s; with kin_only, only groups sharing a skill
	-- with their primary that nobody else has at 1.
	local function pick(s, kin_only)
		local primary = AP.primaries[s]
		local pskills = skill_set(primary and by_id[primary])
		local best, best_staff
		for _, g in ipairs(groups) do
			local p = plan[s][g.id]
			if g.id ~= "Heal" and g.id ~= primary and not owned[g.id] and #S.group_skills(g) > 0
				and p and p > want and prefs[s][g.id] == "Normal"
				and (not kin_only or (uses_any(g, pskills) and holders(survivors, plan, g.id, s, 1) == 0)) then
				local st = holders(survivors, plan, g.id, s, 2)
				if not best or st < best_staff then best, best_staff = g.id, st end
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

---------------------------------------------------------------- coverage

-- Every group needs someone at coverage_priority (3) or better. When nobody
-- has it, the managed survivor with the fewest jobs at that rank who doesn't
-- mind the job (not Indifferent) is raised to it; ties go to the first in the
-- list. In on/off mode any checked box counts. Groups in `skip` (owned by a
-- rule) are left alone.
function S.cover(survivors, managed, groups, plan, prefs, skip)
	local want = AP.Config.coverage_priority
	local enough = U.numbered_mode() and want or U.lowest_priority()
	local load = {}
	for _, s in ipairs(managed) do load[s] = load_of(plan[s], want) end
	for _, g in ipairs(groups) do
		if not (skip and skip[g.id]) and holders(survivors, plan, g.id, nil, enough) == 0 then
			local best
			for _, s in ipairs(managed) do
				local p = plan[s][g.id]
				if p and p > 0 and prefs[s][g.id] ~= "Indifferent"
					and (not best or load[s] < load[best]) then
					best = s
				end
			end
			if best then
				load[best] = load[best] + 1 + #S.raise(best, g.id, want, plan, prefs, skip)
			end
		end
	end
end

---------------------------------------------------------------- on/off mode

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
