"""Auto Priorities: scoring, coverage, needs, locks and the loop."""

from conftest import prio


def everyone(rt, AP):
    AP.set("everyone", True)


def test_priorities_follow_skills_and_interests(mod):
    rt, AP = mod()
    everyone(rt, AP)
    AP.apply()
    medic, chef, builder = prio(rt, "Medic"), prio(rt, "Chef"), prio(rt, "Builder")
    assert medic["Heal"] == 1          # Healing 9
    assert medic["Cook"] == 5          # Cooking 2, Indifferent (-3)
    assert chef["Cook"] == 1           # Cooking 5, Interested (+3)
    assert chef["Construct"] == 4      # Construction 1
    assert builder["Construct"] == 2   # Construction 7
    assert builder["Cook"] == 5        # no skill


def test_every_group_is_covered(mod):
    rt, AP = mod()
    everyone(rt, AP)
    AP.apply()
    survivors = [prio(rt, n) for n in ("Medic", "Chef", "Builder")]
    for group in ("Heal", "Cook", "Harvest", "Construct", "Research", "Deliver"):
        assert any(0 < s[group] <= 2 for s in survivors), group
    assert prio(rt, "Chef")["Harvest"] == 2      # best farmer (3 -> raised to 2)
    assert prio(rt, "Medic")["Research"] == 2    # best researcher (3 -> raised to 2)


def test_only_survivors_with_the_toggle(mod):
    rt, AP = mod()
    rt.execute("Chef.auto_priorities = true")
    AP.apply()
    assert set(prio(rt, "Medic").values()) == {3}   # untouched
    assert prio(rt, "Chef")["Cook"] == 1


def test_forbidden_and_impossible_groups_are_left_alone(mod):
    rt, AP = mod("Builder.cant = { Research = true }")
    everyone(rt, AP)
    AP.apply()
    calls = list(rt.globals().SetCalls.values())
    assert not any(c.startswith("Builder:Heal") for c in calls)      # Healing forbidden
    assert not any(c.startswith("Builder:Research") for c in calls)  # can't research
    assert prio(rt, "Builder")["Heal"] == 3


def test_a_manual_change_locks_that_group(mod):
    rt, AP = mod()
    everyone(rt, AP)
    AP.apply()
    rt.execute('Medic:rfnSetActivityGroupPriority("Cook", 1)')  # the player, in the panel
    AP.flush_pending()
    assert AP.is_locked(rt.globals().Medic, "Cook")
    AP.apply()
    assert prio(rt, "Medic")["Cook"] == 1
    assert AP.stats().locks == 1


def test_a_reset_of_every_group_is_not_a_manual_change(mod):
    rt, AP = mod()
    everyone(rt, AP)
    rt.execute('for g in pairs(ActivityGroups) do Medic:rfnSetActivityGroupPriority(g, 3) end')
    AP.flush_pending()
    assert AP.stats().locks == 0
    assert AP.next_update == 0   # planned again at the next tick


def test_clicking_the_toggle_clears_locks(mod):
    rt, AP = mod()
    rt.execute("Medic.auto_priorities = true")
    AP.check_toggles()
    rt.execute('Medic:rfnSetActivityGroupPriority("Cook", 1)')
    AP.flush_pending()
    assert AP.is_locked(rt.globals().Medic, "Cook")
    rt.execute("Medic.auto_priorities = false")
    AP.check_toggles()
    assert not AP.is_locked(rt.globals().Medic, "Cook")


def test_on_off_mode_uses_checkboxes(mod):
    rt, AP = mod("PriorityUIModeToggled = false")
    everyone(rt, AP)
    AP.apply()
    for name in ("Medic", "Chef", "Builder"):
        assert set(prio(rt, name).values()) <= {0, 3}, name
    assert prio(rt, "Medic")["Cook"] == 0   # lowest -> off
    assert prio(rt, "Medic")["Heal"] == 3   # on


def test_low_food_raises_cook_and_harvest(mod):
    rt, AP = mod("FoodAmount = 0")
    everyone(rt, AP)
    AP.apply()
    assert AP.stats().needs == "LowFood"
    assert prio(rt, "Chef")["Harvest"] == 2   # 3, raised one level
    assert prio(rt, "Medic")["Cook"] == 5     # score below 1: not pulled in


def test_an_injury_raises_heal(mod):
    rt, AP = mod("Builder.hp = 30; Medic.skills.Healing = 6")
    everyone(rt, AP)
    AP.apply()
    assert AP.stats().needs == "Injured"
    assert prio(rt, "Medic")["Heal"] == 1     # 2, raised one level


def test_needs_can_be_turned_off(mod):
    rt, AP = mod("FoodAmount = 0")
    everyone(rt, AP)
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
    rt, AP = mod("CurrentModOptions = { Everyone = true, UpdateHours = 30, CoveragePriority = 1 }")
    assert AP.Config.everyone is True
    assert AP.Config.update_hours == 24
    assert AP.Config.coverage_priority == 1


def test_set_rejects_unknown_and_mistyped_settings(mod):
    rt, AP = mod()
    assert AP.set("nope", 1)[0] is None
    assert AP.set("everyone", "yes")[0] is None
    assert AP.set("need_boost", 9) == 4


def test_step_runs_a_pass_then_waits(mod):
    rt, AP = mod()
    everyone(rt, AP)
    AP.next_update = 0
    AP.step(100000)
    assert AP.stats().passes == 1
    assert AP.next_update == 12345 + 2 * 60000   # GameTime() + update_hours
    AP.step(200000)
    assert AP.stats().passes == 1
