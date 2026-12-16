"""Rules: Emelin is the only cook, Ken the only scavenger, everyone heals at 1 or 2."""

from conftest import prio


def run(mod, scene=""):
    rt, AP = mod(scene)
    AP.set("everyone", True)
    AP.apply()
    return rt, AP


def test_emelin_is_the_only_cook(mod):
    rt, AP = run(mod, 'Medic.id = "Emelin"')   # Emelin, though Chef cooks better
    assert prio(rt, "Medic")["Cook"] == 1
    assert prio(rt, "Chef")["Cook"] == 0
    assert prio(rt, "Builder")["Cook"] == 0
    assert "EmelinCooks" in AP.stats().rules


def test_no_emelin_no_rule(mod):
    rt, AP = run(mod)
    assert prio(rt, "Chef")["Cook"] == 1
    assert prio(rt, "Medic")["Cook"] == 5
    assert "EmelinCooks" not in AP.stats().rules


def test_emelin_who_cannot_cook_does_not_stop_the_others(mod):
    rt, AP = run(mod, 'Medic.id = "Emelin"; Medic.cant = { Cooking = true }')
    assert prio(rt, "Chef")["Cook"] == 1
    assert "EmelinCooks" not in AP.stats().rules


def test_ken_is_the_only_scavenger(mod):
    rt, AP = run(mod, 'Builder.id = "Ken"; Chef.skills.Physical = 9')
    assert prio(rt, "Builder")["Scavenge"] == 1
    assert prio(rt, "Chef")["Scavenge"] == 0
    assert prio(rt, "Medic")["Scavenge"] == 0


def test_without_ken_scavenging_is_covered_as_usual(mod):
    rt, AP = run(mod, "Chef.skills.Physical = 9")
    assert prio(rt, "Chef")["Scavenge"] == 1
    assert prio(rt, "Medic")["Scavenge"] == 5


def test_rules_can_be_turned_off(mod):
    rt, AP = mod('Medic.id = "Emelin"; Builder.id = "Ken"')
    AP.set("everyone", True)
    AP.set("emelin_only_cook", False)
    AP.set("ken_only_scavenger", False)
    AP.set("heal_all_capable", False)
    AP.apply()
    assert prio(rt, "Chef")["Cook"] == 1
    assert prio(rt, "Chef")["Heal"] == 5
    assert AP.stats().rules == ""


def test_everyone_capable_heals_at_1_or_2(mod):
    rt, AP = run(mod)
    assert prio(rt, "Medic")["Heal"] == 1    # Healing 9 keeps 1
    assert prio(rt, "Chef")["Heal"] == 2     # Healing 0, capped to 2
    assert prio(rt, "Builder")["Heal"] == 3  # Healing forbidden: untouched


def test_a_locked_group_beats_a_rule(mod):
    rt, AP = mod('Medic.id = "Emelin"')
    AP.set("everyone", True)
    AP.apply()
    rt.execute('Chef:rfnSetActivityGroupPriority("Cook", 2)')   # the player
    AP.flush_pending()
    AP.apply()
    assert prio(rt, "Chef")["Cook"] == 2
    assert prio(rt, "Medic")["Cook"] == 1


def test_only_managed_survivors_are_changed(mod):
    rt, AP = mod('Medic.id = "Emelin"; Medic.auto_priorities = true; Chef.auto_priorities = true')
    AP.apply()
    assert prio(rt, "Chef")["Cook"] == 0
    assert prio(rt, "Builder")["Cook"] == 3   # toggle off: left alone


def test_on_off_mode(mod):
    rt, AP = run(mod, 'PriorityUIModeToggled = false; Medic.id = "Emelin"')
    assert prio(rt, "Medic")["Cook"] == 3   # on
    assert prio(rt, "Chef")["Cook"] == 0    # off
    for name in ("Medic", "Chef"):
        assert prio(rt, name)["Heal"] == 3, name   # everyone who can heal: on


def test_mod_options_switch_rules(mod):
    rt, AP = mod("CurrentModOptions = { EmelinOnlyCook = false, HealAllCapable = false }")
    assert AP.Config.emelin_only_cook is False
    assert AP.Config.ken_only_scavenger is True
    assert AP.Config.heal_all_capable is False
