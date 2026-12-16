"""Auto Priorities: preferences, critical jobs, primaries, coverage, needs, locks
and the loop.

With everyone managed and nothing else going on, the colony in conftest.py
plans to (columns left to right):

            Heal Construct Harvest Scavenge Cook Research Deliver
  Medic       1      3        4       1*      5      3c       3
  Chef        1      3        1*      4       2      4        3
  Builder     -      1*       4       4       3      0        3

  * primary job   c coverage   - forbidden (left to the game)
"""

from conftest import prio

EXPECTED = {
    "Medic": {"Heal": 1, "Construct": 3, "Harvest": 4, "Scavenge": 1, "Cook": 5, "Research": 3, "Deliver": 3},
    "Chef": {"Heal": 1, "Construct": 3, "Harvest": 1, "Scavenge": 4, "Cook": 2, "Research": 4, "Deliver": 3},
    "Builder": {"Heal": 3, "Construct": 1, "Harvest": 4, "Scavenge": 4, "Cook": 3, "Research": 0, "Deliver": 3},
}


def run(mod, scene=""):
    rt, AP = mod(scene)
    AP.set("everyone", True)
    AP.apply()
    return rt, AP


def test_the_whole_plan(mod):
    rt, AP = run(mod)
    for name, want in EXPECTED.items():
        assert prio(rt, name) == want, name


def test_skill_levels_do_not_matter(mod):
    rt, AP = run(mod, "Medic.skills.Cooking = 10; Chef.skills.Cooking = 0; Builder.skills.Intellectual = 0")
    for name, want in EXPECTED.items():
        assert prio(rt, name) == want, name


def test_heal_is_1_or_2_when_indifferent(mod):
    rt, AP = run(mod, 'Chef.incl.Healing = "Indifferent"')
    assert prio(rt, "Medic")["Heal"] == 1
    assert prio(rt, "Chef")["Heal"] == 2
    assert prio(rt, "Builder")["Heal"] == 3   # forbidden: never touched
    assert not any(c.startswith("Builder:Heal") for c in rt.globals().SetCalls.values())


def test_critical_jobs_are_never_turned_off(mod):
    rt, AP = run(mod)
    assert prio(rt, "Medic")["Cook"] == 5      # Indifferent, but Cook is critical: last, not off
    assert prio(rt, "Builder")["Research"] == 0  # Indifferent, not critical: off


def test_disliked_jobs_can_stay_on(mod):
    rt, AP = mod()
    AP.set("everyone", True)
    AP.set("indifferent_off", False)
    AP.apply()
    assert prio(rt, "Builder")["Research"] == 5


def test_each_survivor_has_one_primary_job(mod):
    rt, AP = run(mod)
    assert AP.stats().primaries == "10:Scavenge,11:Harvest,12:Construct"
    for name, want in EXPECTED.items():
        ones = [g for g, p in prio(rt, name).items() if p == 1 and g != "Heal"]
        assert len(ones) == 1, name


def test_primaries_spread_across_jobs(mod):
    # Medic and Chef both like cooking; Medic has fewer likes, so picks first.
    rt, AP = run(mod, 'Medic.incl = { Cooking = "Interested" }')
    assert prio(rt, "Medic")["Cook"] == 1
    assert prio(rt, "Chef")["Harvest"] == 1
    assert prio(rt, "Chef")["Cook"] == 2


def test_coverage_goes_to_the_least_loaded(mod):
    rt, AP = run(mod)
    # Nobody likes Research: Medic (4 jobs at 3 or better) gets it, not Chef (5).
    assert prio(rt, "Medic")["Research"] == 3
    assert prio(rt, "Chef")["Research"] == 4


def test_every_survivor_starts_checked(mod):
    rt, AP = mod()
    assert rt.globals().g_Classes.Human.auto_priorities is True
    AP.apply()   # no "everyone" option needed
    for name, want in EXPECTED.items():
        assert prio(rt, name) == want, name


def test_only_survivors_with_the_toggle(mod):
    rt, AP = mod("Medic.auto_priorities = false; Builder.auto_priorities = false")
    AP.apply()
    assert set(prio(rt, "Medic").values()) == {3}   # untouched
    assert prio(rt, "Chef")["Harvest"] == 1


def test_impossible_groups_are_left_alone(mod):
    rt, AP = run(mod, "Builder.cant = { Research = true }")
    assert not any(c.startswith("Builder:Research") for c in rt.globals().SetCalls.values())
    assert prio(rt, "Builder")["Research"] == 3


def test_a_manual_change_locks_that_group(mod):
    rt, AP = run(mod)
    rt.execute('Medic:rfnSetActivityGroupPriority("Cook", 1)')  # the player, in the panel
    AP.flush_pending()
    assert AP.is_locked(rt.globals().Medic, "Cook")
    AP.apply()
    assert prio(rt, "Medic")["Cook"] == 1
    assert AP.stats().locks == 1


def test_a_reset_of_every_group_is_not_a_manual_change(mod):
    rt, AP = mod()
    AP.set("everyone", True)
    rt.execute('for g in pairs(ActivityGroups) do Medic:rfnSetActivityGroupPriority(g, 3) end')
    AP.flush_pending()
    assert AP.stats().locks == 0
    assert AP.next_update == 0   # planned again at the next tick


def test_clicking_the_toggle_clears_locks(mod):
    rt, AP = mod()
    AP.check_toggles()   # checked by default
    rt.execute('Medic:rfnSetActivityGroupPriority("Cook", 1)')
    AP.flush_pending()
    assert AP.is_locked(rt.globals().Medic, "Cook")
    rt.execute("Medic.auto_priorities = false")   # unchecked
    AP.check_toggles()
    assert not AP.is_locked(rt.globals().Medic, "Cook")


def test_on_off_mode_uses_checkboxes(mod):
    rt, AP = run(mod, "PriorityUIModeToggled = false")
    for name in EXPECTED:
        assert set(prio(rt, name).values()) <= {0, 3}, name
    assert prio(rt, "Builder")["Research"] == 0   # disliked: off
    assert prio(rt, "Medic")["Cook"] == 3         # critical: on


def test_low_food_raises_cook_and_harvest(mod):
    rt, AP = run(mod, "FoodAmount = 0")
    assert AP.stats().needs == "LowFood"
    assert prio(rt, "Chef")["Cook"] == 1      # 2, raised one level
    assert prio(rt, "Builder")["Cook"] == 2   # 3, raised one level
    assert prio(rt, "Medic")["Cook"] == 5     # Indifferent: not pulled in


def test_needs_can_be_turned_off(mod):
    rt, AP = mod("FoodAmount = 0")
    AP.set("everyone", True)
    AP.set("react_to_needs", False)
    AP.apply()
    assert AP.stats().needs == ""


def test_the_toggle_is_added_to_restrictions(mod):
    rt, AP = mod()
    ids = [r.id for r in rt.globals().g_Classes.Human.UnitRestrictions.values()]
    assert ids.count("auto_priorities") == 1
    AP.install()
    ids = [r.id for r in rt.globals().g_Classes.Human.UnitRestrictions.values()]
    assert ids.count("auto_priorities") == 1


def test_mod_options_are_read_and_clamped(mod):
    rt, AP = mod("CurrentModOptions = { Everyone = true, UpdateHours = 30, CoveragePriority = 1, IndifferentOff = false }")
    assert AP.Config.everyone is True
    assert AP.Config.update_hours == 24
    assert AP.Config.coverage_priority == 1
    assert AP.Config.indifferent_off is False


def test_set_rejects_unknown_and_mistyped_settings(mod):
    rt, AP = mod()
    assert AP.set("nope", 1)[0] is None
    assert AP.set("everyone", "yes")[0] is None
    assert AP.set("need_boost", 9) == 4


def test_step_runs_a_pass_then_waits(mod):
    rt, AP = mod()
    AP.set("everyone", True)
    AP.next_update = 0
    AP.step(100000)
    assert AP.stats().passes == 1
    assert AP.next_update == 12345 + 2 * 60000   # GameTime() + update_hours
    AP.step(200000)
    assert AP.stats().passes == 1


def test_keeps_trying_until_there_is_someone_to_plan(mod):
    # Main menu or the moments before landing: no survivors yet.
    rt, AP = mod("UIPlayer.labels.Survivors = {}")
    AP.step(100000)
    assert AP.next_update == 0
    rt.execute("UIPlayer.labels.Survivors = { Medic, Chef, Builder }")
    AP.step(102000)
    assert prio(rt, "Medic")["Heal"] == 1
    assert AP.next_update == 12345 + 2 * 60000


def test_a_new_game_plans_at_once(mod):
    rt, AP = mod()
    AP.step(100000)
    assert AP.next_update > 0
    rt.execute("function GameTime() return 500 end")   # a new map: the clock starts over
    rt.execute("Medic.prio.Heal = 3")
    AP.step(102000)
    assert prio(rt, "Medic")["Heal"] == 1


def test_a_new_survivor_plans_at_once(mod):
    rt, AP = mod("UIPlayer.labels.Survivors = { Medic, Chef }")
    AP.step(100000)
    assert prio(rt, "Builder")["Construct"] == 3
    rt.execute("table.insert(UIPlayer.labels.Survivors, Builder)")
    AP.step(102000)
    assert prio(rt, "Builder")["Construct"] == 1


def test_game_start_messages_plan_at_once(mod):
    rt, AP = mod()
    for msg in ("GameStarted", "NewMapLoaded", "LoadGame", "HumanInit"):
        AP.next_update = 10 ** 9
        rt.execute(f'Msg("{msg}")')
        assert AP.next_update == 0, msg


def test_the_panel_is_told_to_redraw_changed_survivors(mod):
    rt, AP = mod("Builder.auto_priorities = false")
    AP.apply()
    assert sorted(rt.globals().Modified.values()) == ["Chef", "Medic"]
    rt.execute("Modified = {}")
    AP.apply()   # nothing changed: no redraw
    assert list(rt.globals().Modified.values()) == []


def test_a_new_game_switches_to_numbered_priorities(mod):
    rt, AP = mod("PriorityUIModeToggled = false")
    rt.execute('Msg("NewGame")')
    AP.step(100000)
    g = rt.globals()
    assert g.PriorityUIModeToggled is True
    assert g.ModeToggles == 1
    assert prio(rt, "Builder")["Construct"] == 1   # ranks, not on/off
    AP.step(102000)
    assert g.ModeToggles == 1   # only once


def test_waits_for_survivors_before_switching(mod):
    rt, AP = mod("PriorityUIModeToggled = false; UIPlayer.labels.Survivors = {}")
    rt.execute('Msg("NewGame")')
    AP.step(100000)
    assert rt.globals().ModeToggles == 0
    rt.execute("UIPlayer.labels.Survivors = { Medic, Chef, Builder }")
    AP.step(102000)
    assert rt.globals().ModeToggles == 1


def test_a_loaded_save_keeps_simple_priorities(mod):
    rt, AP = mod("PriorityUIModeToggled = false")
    rt.execute('Msg("LoadGame")')
    AP.step(100000)
    assert rt.globals().PriorityUIModeToggled is False
    assert set(prio(rt, "Medic").values()) <= {0, 3}


def test_switching_can_be_turned_off(mod):
    rt, AP = mod("PriorityUIModeToggled = false; CurrentModOptions = { NumberedPriorities = false }")
    rt.execute('Msg("NewGame")')
    AP.step(100000)
    assert rt.globals().PriorityUIModeToggled is False


def test_a_mode_change_plans_again(mod):
    rt, AP = mod("PriorityUIModeToggled = false")
    AP.step(100000)
    assert prio(rt, "Builder")["Construct"] == 3   # on/off
    rt.execute('NetSyncEvent("ToggleActivityPriorityMode", UIPlayer)')   # the player clicks
    assert AP.next_update == 0
    AP.step(102000)
    assert prio(rt, "Builder")["Construct"] == 1
