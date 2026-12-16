-- Auto Priorities: the core (settings, helpers, locks, options, API). Loaded
-- first; Scoring.lua, Needs.lua and Rules.lua add to the AutoPriorities table,
-- and Apply.lua, loaded last, applies the plan and runs the loop.
--
-- The mod sandbox has no math library and errors on undefined globals, so
-- every engine global is read with rawget (U.global) and every engine call is
-- pcall'ed (U.call). All code files of the mod share one environment, so the
-- AutoPriorities table set here is visible to the other files.
--
-- Game facts this relies on (ModTools/Src):
--   CommonLua/Libs/Camp/UnitComponents/UnitActivity.lua
--     unit:rfnSetActivityGroupPriority(group_id, p)  p = 0 (off) .. lowest; 1 is highest
--     unit:GetUnscaledActivityGroupsPriorities()     { [group_id] = p or nil }
--     Msg("ActivityPriorityChanged", unit, group_id, p) after every group change
--     PriorityUIModeToggled: true = numbered priorities, false = on/off checkboxes
--   CommonLua/Libs/Camp/UnitComponents/UnitSkill.lua
--     unit:GetSkillLevel(skill), unit:GetSkillInclination(skill).id
--     inclinations: Normal, Interested, Indifferent (max level 6), Forbidden
--   Lua/ProjectOptions.lua: account option LowestActivityPriority (default 5)

local AP = rawget(_G, "AutoPriorities")
if not AP then AP = {}; rawset(_G, "AutoPriorities", AP) end

AP.Version = "0.2.0"
AP.API = 1

-- Settings. Mod options (items.lua) override the ones they name; see
-- AP.read_options. Other mods change them with AP.set.
AP.Config = AP.Config or {
	tick_ms = 2000,              -- real-time loop period
	install_every_ms = 5000,     -- re-check the restriction toggle is in place
	bulk_groups = 6,             -- this many changes to one survivor in a tick is a reset, not a lock
	update_hours = 2,            -- game hours between priority passes
	everyone = false,            -- manage every survivor, not just those with the toggle
	react_to_needs = true,       -- raise priorities for urgent colony needs
	numbered_mode = true,        -- switch a new game from Simple Priorities to numbers
	use_traits = true,           -- specialist traits (Master Builder, ...) count as Interested
	-- Ranks and steps (Scoring.lua). Skill levels rise fast, so preferences
	-- (skill inclinations and traits) decide. Equal ranks are worked left to
	-- right in the priorities panel (Heal first, Deliver last).
	critical_groups = "Heal,Handle,Construct,Cook,Deliver", -- never turned off
	primary_priority = 1,        -- each survivor's primary job
	primary_family = true,       -- liked jobs sharing the primary's skill or trait go to 1 too
	linked_groups = "Harvest+Farm,Observe+Research", -- one job group in two columns: they share a rank
	use_secondary = true,        -- a survivor with no 2 gets a secondary job there
	secondary_priority = 2,
	heal_priority = 1,           -- Heal (critical, leftmost: done before the primary)
	heal_indifferent_priority = 2, -- Heal for a survivor Indifferent to Healing
	handle_priority = 2,         -- Handle (rescue, bury, haul away), for everyone
	interested_priority = 2,     -- other Interested jobs
	critical_priority = 3,       -- critical jobs
	normal_priority = 4,         -- other jobs
	critical_indifferent_priority = 5, -- critical jobs they're Indifferent to (clamped to the lowest)
	indifferent_off = true,      -- non-critical Indifferent jobs are turned off (0)
	coverage_priority = 3,       -- every group gets someone at this priority or better
	required_groups = "Cook,Farm,Ranch,Construct", -- must have someone at required_priority
	required_priority = 2,       -- (Farm is the panel's Plant column)
	use_required = true,         -- run the required-jobs sweep
	-- Needs (Needs.lua)
	low_food_per_survivor = 15000, -- Food (x1000) per survivor that counts as low
	need_boost = 1,              -- priority levels a need raises a group by
}

AP.Limits = {
	update_hours = { 1, 24 },
	coverage_priority = { 1, 5 },
	required_priority = { 1, 5 },
	secondary_priority = { 1, 5 },
	primary_priority = { 1, 5 },
	heal_priority = { 1, 5 },
	heal_indifferent_priority = { 1, 5 },
	handle_priority = { 1, 5 },
	interested_priority = { 1, 5 },
	critical_priority = { 1, 5 },
	normal_priority = { 1, 5 },
	critical_indifferent_priority = { 1, 5 },
	low_food_per_survivor = { 0, 1000000 },
	need_boost = { 0, 4 },
}

-- The per-survivor toggle (a field on the unit, shown in Other restrictions),
-- checked by default.
AP.toggle = "auto_priorities"
-- Per-unit set of locked groups: { [group_id] = true }. Saved with the unit.
AP.locks_field = "auto_priorities_locks"

---------------------------------------------------------------- helpers

local U = {}
AP.Util = U

function U.global(name)
	local ok, v = pcall(rawget, _G, name)
	if ok then return v end
end

function U.call(obj, method, ...)
	local fn = obj and obj[method]
	if type(fn) ~= "function" then return nil end
	local ok, a, b = pcall(fn, obj, ...)
	if ok then return a, b end
end

function U.field(obj, name)
	local ok, v = pcall(function() return obj[name] end)
	if ok then return v end
end

function U.valid(obj)
	local fn = U.global("IsValid")
	if type(fn) == "function" then
		local ok, r = pcall(fn, obj)
		return ok and r and true or false
	end
	return type(obj) == "table"
end

local function time_of(name)
	local fn = U.global(name)
	if type(fn) == "function" then
		local ok, t = pcall(fn)
		if ok and type(t) == "number" then return t end
	end
	return 0
end

function U.real_time() return time_of("RealTime") end
function U.game_time() return time_of("GameTime") end

function U.const(name, default)
	local c = U.global("const")
	local v = type(c) == "table" and c[name]
	if v == nil then return default end
	return v
end

function U.log(msg)
	local p = U.global("print")
	if p then pcall(p, "[AutoPriorities] " .. tostring(msg)) end
end

function U.text(id, s)
	local T = U.global("T")
	if type(T) == "function" then
		local ok, v = pcall(T, id, s)
		if ok and v then return v end
	end
	return s
end

function U.clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

-- Tells the UI an object changed (ObjModified), so open panels redraw it.
function U.modified(obj)
	local fn = U.global("ObjModified")
	if type(fn) == "function" then pcall(fn, obj) end
end

function U.player()
	local p = U.global("UIPlayer")
	return type(p) == "table" and p or nil
end

function U.label(name)
	local p = U.player()
	local list = p and type(p.labels) == "table" and p.labels[name]
	return type(list) == "table" and list or {}
end

function U.survivors() return U.label("Survivors") end

function U.alive(s)
	return U.valid(s) and not U.call(s, "IsDead")
end

-- The lowest (least urgent) priority the player's settings allow, default 5.
function U.lowest_priority()
	local get = U.global("GetAccountStorageOptionValue")
	if type(get) == "function" then
		local ok, v = pcall(get, "LowestActivityPriority")
		if ok and type(v) == "number" and v >= 1 then return v end
	end
	return U.const("MinHighestActivityPriorityValue", 5)
end

-- True when the priorities panel shows numbers; false for on/off checkboxes.
function U.numbered_mode()
	return U.global("PriorityUIModeToggled") and true or false
end

-- Activity groups that exist in this scenario, in column order (SortKey):
-- { { id =, activities = { activity_def, ... } }, ... }
function U.activity_groups()
	local groups, types = U.global("ActivityGroups"), U.global("ActivityTypes")
	if type(groups) ~= "table" or type(types) ~= "table" then return {} end
	local match = U.global("MatchGameScenarioTags")
	local function allowed(def)
		if type(match) ~= "function" then return true end
		local ok, r = pcall(match, def.AllowedInScenarios)
		return not ok or r and true or false
	end
	local out = {}
	for id, g in pairs(groups) do
		if type(g) == "table" and allowed(g) then
			local acts = {}
			for _, aid in ipairs(g.Activities or {}) do
				local a = types[aid]
				if type(a) == "table" and allowed(a) then acts[#acts + 1] = a end
			end
			if #acts > 0 then
				out[#out + 1] = { id = id, activities = acts, sort = tonumber(g.SortKey) or 1e9 }
			end
		end
	end
	table.sort(out, function(a, b)
		if a.sort ~= b.sort then return a.sort < b.sort end
		return a.id < b.id
	end)
	return out
end

-- The survivor's current priority for each group: { [group_id] = p } (0 = off).
function U.current_priorities(s)
	local t = U.call(s, "GetUnscaledActivityGroupsPriorities")
	local out = {}
	for k, v in pairs(type(t) == "table" and t or {}) do out[k] = v end
	return out
end

-- Adds the toggle to every survivor's Other restrictions (character panel).
-- The panel's checkbox calls rfnSetRestriction(id, value), which sets unit[id].
function U.install_restriction(spec)
	local classes = U.global("g_Classes")
	local human = type(classes) == "table" and classes.Human
	local list = type(human) == "table" and human.UnitRestrictions
	if type(list) ~= "table" then return false end
	for _, r in ipairs(list) do
		if r.id == spec.id then return true end
	end
	list[#list + 1] = {
		id = spec.id,
		display_name = spec.display_name,
		rollover_title = spec.rollover_title or spec.display_name,
		rollover_text = spec.rollover_text,
		default = spec.default or false,
		condition = spec.condition,
	}
	-- The class field is every survivor's value until their box is clicked
	-- (as OnMsg.ClassesGenerate in CommonLua/Libs/Camp/Unit.lua does).
	if rawget(human, spec.id) == nil then human[spec.id] = spec.default or false end
	return true
end

---------------------------------------------------------------- locks
-- A group the player sets by hand is locked for that survivor: Auto
-- Priorities leaves it alone until the survivor's toggle is clicked again.

function AP.locks(s)
	local t = U.field(s, AP.locks_field)
	if type(t) ~= "table" then
		t = {}
		pcall(function() s[AP.locks_field] = t end)
	end
	return t
end

function AP.is_locked(s, group_id)
	local t = U.field(s, AP.locks_field)
	return type(t) == "table" and t[group_id] == true
end

function AP.unlock(s, group_id)
	if group_id then
		AP.locks(s)[group_id] = nil
	else
		pcall(function() s[AP.locks_field] = {} end)
	end
end

-- Is this survivor managed by Auto Priorities?
function AP.managed(s)
	if not U.alive(s) then return false end
	if AP.Config.everyone then return true end
	return U.field(s, AP.toggle) == true
end

---------------------------------------------------------------- mod options

-- Mod options from items.lua, by option id -> Config key.
AP.option_keys = {
	Everyone = "everyone",
	ReactToNeeds = "react_to_needs",
	UpdateHours = "update_hours",
	CoveragePriority = "coverage_priority",
	HandlePriority = "handle_priority",
	EmelinOnlyCook = "emelin_only_cook",
	KenOnlyScavenger = "ken_only_scavenger",
	IndifferentOff = "indifferent_off",
	NumberedPriorities = "numbered_mode",
	SpecialistTraits = "use_traits",
	RequiredJobs = "use_required",
	SecondaryJobs = "use_secondary",
}

function AP.read_options()
	local opts = U.global("CurrentModOptions")
	if type(opts) ~= "table" then return end
	for opt, key in pairs(AP.option_keys) do
		local v = U.field(opts, opt)
		if v ~= nil then AP.set(key, v) end
	end
end

---------------------------------------------------------------- public API
-- For other mods (e.g. the SAD Bridge). Each mod runs in its own environment,
-- so they find this table through ModsLoaded (mod.id == "AutoPriorities",
-- mod.env.AutoPriorities) and check AP.API.

local function copy_settings(cfg)
	local out = {}
	for k, v in pairs(cfg or {}) do
		local t = type(v)
		if t == "number" or t == "boolean" or t == "string" then out[k] = v end
	end
	return out
end

function AP.describe()
	return {
		version = AP.Version, api = AP.API, toggle = AP.toggle,
		config = copy_settings(AP.Config), limits = AP.Limits,
		stats = AP.stats and AP.stats() or nil,
	}
end

-- Changes one setting (existing keys only, same type; numbers clamped).
-- Returns the value set, or nil and an error.
function AP.set(key, value)
	local cur = AP.Config[key]
	local t = type(cur)
	if t ~= "number" and t ~= "boolean" and t ~= "string" then
		return nil, "no setting '" .. tostring(key) .. "'"
	end
	if t == "number" then value = tonumber(value) end
	if type(value) ~= t then return nil, key .. " must be a " .. t end
	local lim = AP.Limits[key]
	if t == "number" and lim then value = U.clamp(value, lim[1], lim[2]) end
	AP.Config[key] = value
	return value
end

-- Turns a survivor's toggle on or off, as the panel's checkbox does.
function AP.set_toggle(unit, on)
	if not U.valid(unit) then return nil, "not a valid unit" end
	on = on and true or false
	U.call(unit, "rfnSetRestriction", AP.toggle, on)
	if U.field(unit, AP.toggle) ~= on then unit[AP.toggle] = on end
	return true
end
