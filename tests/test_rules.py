"""Rules: Emelin is the only cook, Ken the only scavenger."""

from conftest import prio


def run(mod, scene=""):
    rt, AP = mod(scene)
    AP.set("everyone", True)
    AP.apply()
    return rt, AP


def test_emelin_is_the_only_cook(mod):
    rt, AP = run(mod, 'Chef.id = "Emelin"')
    assert prio(rt, "Chef")["Cook"] == 1      # her primary job
    assert prio(rt, "Chef")["Harvest"] == 2   # still liked, no longer primary
    assert prio(rt, "Medic")["Cook"] == 0     # off, though Cook is critical
    assert prio(rt, "Builder")["Cook"] == 0
    assert "EmelinCooks" in AP.stats().rules
    assert "Emelin:Cook" in AP.stats().primaries


def test_no_emelin_no_rule(mod):
    rt, AP = run(mod)
    assert prio(rt, "Builder")["Cook"] == 3
    assert "EmelinCooks" not in AP.stats().rules


def test_emelin_who_cannot_cook_does_not_stop_the_others(mod):
    rt, AP = run(mod, 'Chef.id = "Emelin"; Chef.cant = { Cooking = true }')
    assert prio(rt, "Builder")["Cook"] == 2   # Cook is required: someone takes it
    assert "EmelinCooks" not in AP.stats().rules


def test_ken_is_the_only_scavenger(mod):
    rt, AP = run(mod, 'Builder.id = "Ken"')
    assert prio(rt, "Builder")["Scavenge"] == 1   # his primary job
    assert prio(rt, "Builder")["Construct"] == 2  # still liked
    assert prio(rt, "Medic")["Scavenge"] == 0
    assert prio(rt, "Chef")["Scavenge"] == 0


def test_rules_can_be_turned_off(mod):
    rt, AP = mod('Chef.id = "Emelin"; Builder.id = "Ken"')
    AP.set("everyone", True)
    AP.set("emelin_only_cook", False)
    AP.set("ken_only_scavenger", False)
    AP.apply()
    assert prio(rt, "Builder")["Cook"] == 3
    assert prio(rt, "Builder")["Construct"] == 1
    assert AP.stats().rules == ""


def test_a_hand_change_does_not_beat_a_rule(mod):
    # Managed survivors' priorities are the mod's: to cook alongside Emelin,
    # Builder would have to be unchecked (see the next test).
    rt, AP = run(mod, 'Chef.id = "Emelin"')
    rt.execute('Builder:rfnSetActivityGroupPriority("Cook", 2)')   # the player
    AP.apply()
    assert prio(rt, "Builder")["Cook"] == 0
    assert prio(rt, "Chef")["Cook"] == 1


def test_only_managed_survivors_are_changed(mod):
    rt, AP = mod('Chef.id = "Emelin"; Builder.auto_priorities = false')
    AP.apply()
    assert prio(rt, "Medic")["Cook"] == 0
    assert prio(rt, "Builder")["Cook"] == 3   # toggle off: left alone


def test_on_off_mode(mod):
    rt, AP = run(mod, 'PriorityUIModeToggled = false; Chef.id = "Emelin"')
    assert prio(rt, "Chef")["Cook"] == 3    # on
    assert prio(rt, "Medic")["Cook"] == 0   # off


def test_mod_options_switch_rules(mod):
    rt, AP = mod("CurrentModOptions = { EmelinOnlyCook = false }")
    assert AP.Config.emelin_only_cook is False
    assert AP.Config.ken_only_scavenger is True
