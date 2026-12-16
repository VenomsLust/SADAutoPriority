-- Auto Priorities: applying the plan, noticing manual changes, and the loop.
-- Loaded last.
--
-- Manual changes: the game sends ActivityPriorityChanged(unit, group_id, p)
-- after every group change. Changes made while AP.applying is set are ours;
-- any other change to a managed survivor locks that group. The game itself
-- also changes every group at once when it resets a survivor's priorities
-- (a new survivor, the panel's reset), so a burst of Config.bulk_groups or
-- more changes for one survivor within one tick is not treated as manual.

local AP = AutoPriorities
local U = AP.Util

AP.Config.bulk_groups = AP.Config.bulk_groups or 6

AP.counters = AP.counters or { passes = 0, changes = 0, locks = 0, needs = "", rules = "" }
AP.pending = AP.pending or {}         -- unit -> { [group_id] = true } this tick
AP.last_toggle = AP.last_toggle or setmetatable({}, { __mode = "k" })
AP.next_update = AP.next_update or 0  -- game time of the next pass

function AP.stats()
	local c = AP.counters
	local primaries = {}
	for s, gid in pairs(AP.primaries or {}) do
		local name = U.field(s, "id") or U.field(s, "handle") or "?"
		primaries[#primaries + 1] = tostring(name) .. ":" .. tostring(gid)
	end
	table.sort(primaries)
	return { passes = c.passes, changes = c.changes, locks = c.locks, needs = c.needs,
		rules = c.rules, primaries = table.concat(primaries, ","),
		required = table.concat(AP.required_filled or {}, ",") }
end

---------------------------------------------------------------- applying

local function set_priority(s, group_id, p)
	AP.applying = true
	local ok = pcall(s.rfnSetActivityGroupPriority, s, group_id, p)
	AP.applying = false
	return ok
end

-- One pass: plans every managed survivor and sets the groups that differ.
-- Returns the number of groups changed and the number of survivors planned.
function AP.apply()
	local survivors = U.survivors()
	local groups = U.activity_groups()
	if #groups == 0 then return 0, 0 end
	local needs, active = AP.Needs.current()
	local plan, rules = AP.Scoring.plan(survivors, groups, needs)
	local numbered = U.numbered_mode()
	local lowest = U.lowest_priority()
	local changes, managed = 0, 0
	for _, s in ipairs(survivors) do
		local want = plan[s]
		if want then managed = managed + 1 end
		if want and type(U.field(s, "rfnSetActivityGroupPriority")) == "function" then
			local cur = U.current_priorities(s)
			local changed = false
			for _, g in ipairs(groups) do
				local p = want[g.id]
				if p then
					if not numbered then p = AP.Scoring.to_on_off(p, lowest) end
					if (cur[g.id] or 0) ~= p and set_priority(s, g.id, p) then
						changes = changes + 1
						changed = true
					end
				end
			end
			-- Redraw the priorities panel: it only refreshes a survivor's row when
			-- they are marked modified (rfnSetActivityGroupPriority doesn't).
			if changed then U.modified(s) end
		end
	end
	local c = AP.counters
	c.passes = c.passes + 1
	c.changes = c.changes + changes
	c.needs = table.concat(active, ",")
	c.rules = table.concat(rules or {}, ",")
	return changes, managed
end

-- Run a pass at the next tick, whatever the timer says.
function AP.apply_soon() AP.next_update = 0 end

---------------------------------------------------------------- manual changes

function AP.on_priority_changed(unit, group_id, priority)
	if AP.applying or not AP.managed(unit) or type(group_id) ~= "string" then return end
	local t = AP.pending[unit]
	if not t then t = {}; AP.pending[unit] = t end
	t[group_id] = true
end

-- Turns this tick's outside changes into locks (unless they were a reset).
function AP.flush_pending()
	for unit, groups in pairs(AP.pending) do
		local n = 0
		for _ in pairs(groups) do n = n + 1 end
		if n < AP.Config.bulk_groups and U.alive(unit) then
			local locks = AP.locks(unit)
			for g in pairs(groups) do
				if not locks[g] then
					locks[g] = true
					AP.counters.locks = AP.counters.locks + 1
				end
			end
		elseif n >= AP.Config.bulk_groups then
			AP.apply_soon()   -- the game reset this survivor: plan them again
		end
	end
	AP.pending = {}
end

-- Clicking a survivor's toggle (either way) clears their locks; turning it on
-- plans them at once.
function AP.check_toggles()
	for _, s in ipairs(U.survivors()) do
		if U.valid(s) then
			local on = U.field(s, AP.toggle) == true
			local was = AP.last_toggle[s]
			if was ~= nil and was ~= on then
				AP.unlock(s)
				AP.apply_soon()
			end
			AP.last_toggle[s] = on
		end
	end
end

---------------------------------------------------------------- install

function AP.install()
	return U.install_restriction({
		id = AP.toggle,
		display_name = U.text(889100100001, "Auto priorities"),
		default = true,
		rollover_text = U.text(889100100002,
			"Sets this survivor's work priorities from what they like: one primary job at 1, "
			.. "Heal at 1, liked jobs at 2, and disliked jobs off (or last, if critical). Priorities you change by hand stay as you set them; "
			.. "click this box to let Auto Priorities manage them again."),
	})
end

local function on_msg(name, fn)
	local OnMsg = U.global("OnMsg")
	if type(OnMsg) == "table" then pcall(function() OnMsg[name] = fn end) end
end

on_msg("ActivityPriorityChanged", function(unit, group_id, priority)
	AP.on_priority_changed(unit, group_id, priority)
end)

-- A new game, a loaded save, a new map or a new survivor: plan at the next
-- tick instead of waiting for the timer. (The game resets a new survivor's
-- priorities when they arrive, and every survivor's at game start.)
for _, name in ipairs({ "GameStarted", "NewMapLoaded", "LoadGame", "HumanInit" }) do
	on_msg(name, function() AP.apply_soon() end)
end

-- Every new game starts in Simple Priorities (the PriorityUIModeToggled game
-- var is false), where only on/off is shown and the ranks are lost. A new game
-- is switched to numbered priorities once, as the panel's button does; a loaded
-- save keeps the mode the player chose.
on_msg("NewGame", function()
	AP.switch_mode_pending = true
	AP.apply_soon()
end)

-- The player (or the mod) switched modes: plan again for the new mode.
on_msg("PrioritiesDialogModeChanged", function() AP.apply_soon() end)

function AP.switch_to_numbered()
	AP.switch_mode_pending = false
	if not AP.Config.numbered_mode or U.numbered_mode() then return false end
	local send, player = U.global("NetSyncEvent"), U.player()
	if type(send) ~= "function" or not player then return false end
	local ok = pcall(send, "ToggleActivityPriorityMode", player)
	if ok then AP.apply_soon() end
	return ok
end

on_msg("ApplyModOptions", function(id)
	if id == "AutoPriorities" then
		AP.read_options()
		AP.apply_soon()
	end
end)

---------------------------------------------------------------- loop

-- One tick at real time `now`.
function AP.step(now)
	if now - (AP.last_install or -1e9) >= AP.Config.install_every_ms then
		pcall(AP.install)
		AP.last_install = now
	end
	AP.flush_pending()
	AP.check_toggles()
	if AP.switch_mode_pending and #U.survivors() > 0 then AP.switch_to_numbered() end
	local gt = U.game_time()
	-- Game time going backwards means another map (a new game or a load).
	if AP.last_game_time and gt < AP.last_game_time then AP.apply_soon() end
	AP.last_game_time = gt
	-- Survivors arrived or left.
	local key = AP.survivors_key()
	if key ~= AP.last_survivors then
		AP.last_survivors = key
		AP.apply_soon()
	end
	if gt >= AP.next_update then
		local ok, err, managed = pcall(AP.apply)
		if not ok then U.log("apply error: " .. tostring(err)) end
		if ok and (managed or 0) == 0 then
			AP.next_update = 0   -- nobody to plan yet (main menu, landing): try next tick
		else
			AP.next_update = gt + AP.Config.update_hours * U.const("HourDuration", 60000)
		end
	end
end

-- Which survivors are here, as a string (handles in list order).
function AP.survivors_key()
	local out = {}
	for _, s in ipairs(U.survivors()) do
		out[#out + 1] = tostring(U.field(s, "handle") or s)
	end
	return table.concat(out, ",")
end

function AP.Start()
	if AP.running then return end
	local create, sleep = U.global("CreateRealTimeThread"), U.global("Sleep")
	if type(create) ~= "function" or type(sleep) ~= "function" then return end
	AP.running = true
	create(function()
		while AP.running do
			local ok, err = pcall(AP.step, U.real_time())
			if not ok then U.log("error: " .. tostring(err)) end
			sleep(AP.Config.tick_ms)
		end
	end)
end

AP.read_options()
pcall(AP.install)
AP.Start()
