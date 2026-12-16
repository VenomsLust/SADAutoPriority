"""Auto Priorities: preferences, critical jobs, primaries, coverage, needs, hand changes
and the loop.

With everyone managed and nothing else going on, the colony in conftest.py
plans to (columns left to right):

            Heal Construct Harvest Scavenge Cook Research Deliver
  Medic       1      3        4       1*      5      2s       3
  Chef        1      3        1*      4       2      4        3
  Builder     -      1*       2s      4       3      0        3

  * primary job   s secondary job   - forbidden (left to the game)
"""

from conftest import prio

EXPECTED = {
    "Medic": {"Heal": 1, "Construct": 3, "Harvest": 4, "Scavenge": 1, "Cook": 5, "Research": 2, "Deliver": 3},
    "Chef": {"Heal": 1, "Construct": 3, "Harvest": 1, "Scavenge": 4, "Cook": 2, "Research": 4, "Deliver": 3},
    "Builder": {"Heal": 3, "Construct": 1, "Harvest": 2, "Scavenge": 4, "Cook": 3, "Research": 0, "Deliver": 3},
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
    rt, AP = run(mod, "CurrentModOptions = { SecondaryJobs = false }; ")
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


def test_a_hand_change_to_a_managed_survivor_is_put_back(mod):
    rt, AP = run(mod)
    AP.next_update = 10 ** 9
    rt.execute('Medic:rfnSetActivityGroupPriority("Cook", 1)')  # the player, in the panel
    assert AP.next_update == 0                     # a pass at the next tick
    assert AP.stats().put_back == 1
    AP.apply()
    assert prio(rt, "Medic")["Cook"] == EXPECTED["Medic"]["Cook"]


def test_an_unchecked_survivor_keeps_hand_changes(mod):
    rt, AP = mod("Medic.auto_priorities = false")
    AP.apply()
    AP.next_update = 10 ** 9
    rt.execute('Medic:rfnSetActivityGroupPriority("Cook", 1)')
    assert AP.next_update == 10 ** 9               # not the mod's business
    AP.apply()
    assert prio(rt, "Medic")["Cook"] == 1


def test_the_mods_own_changes_are_not_put_back(mod):
    rt, AP = run(mod)
    AP.next_update = 10 ** 9
    rt.execute("for _, s in ipairs({ Medic, Chef, Builder }) do for g in pairs(s.prio) do s.prio[g] = 4 end end")
    AP.apply()                                     # sets many groups itself
    assert AP.next_update == 10 ** 9
    assert AP.stats().put_back == 0


def test_clicking_the_toggle_plans_at_once(mod):
    rt, AP = mod()
    AP.check_toggles()   # checked by default
    AP.next_update = 10 ** 9
    rt.execute("Medic.auto_priorities = false")   # unchecked
    AP.check_toggles()
    assert AP.next_update == 0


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


def test_a_specialist_trait_counts_as_interest(mod):
    # Medic is Indifferent to cooking, but an Exquisite Cook (the game's spelling):
    # Cook becomes their only liked job, so it is their primary.
    rt, AP = run(mod, "Medic.traits = { ExcquisiteCook = true }")
    assert prio(rt, "Medic")["Cook"] == 1
    assert AP.Scoring.trait_for(rt.globals().Medic, "Cook") == "ExcquisiteCook"


def test_a_trait_turns_a_disliked_job_into_a_liked_one(mod):
    # Builder is Indifferent to research (off), but a Genius: liked, at 2.
    rt, AP = run(mod, "Builder.traits = { Genius = true }")
    assert prio(rt, "Builder")["Research"] == 2
    assert prio(rt, "Builder")["Construct"] == 1   # still the primary (leftmost)


def test_a_trait_does_not_unforbid(mod):
    rt, AP = run(mod, "Builder.traits = { ImpeccableHealer = true }")
    assert prio(rt, "Builder")["Heal"] == 3   # Healing forbidden: untouched


def test_traits_can_be_ignored(mod):
    rt, AP = mod("Medic.traits = { ExcquisiteCook = true }; CurrentModOptions = { SpecialistTraits = false }")
    AP.set("everyone", True)
    AP.apply()
    assert prio(rt, "Medic")["Cook"] == 5


def test_required_job_with_nobody_at_2_gets_someone(mod):
    # Chef no longer likes cooking: Cook is 3 for Chef and Builder, 5 for Medic.
    rt, AP = run(mod, "CurrentModOptions = { SecondaryJobs = false }; Chef.incl.Cooking = nil")
    # Builder has the least at 1-2 (just Construct) and doesn't mind cooking.
    assert prio(rt, "Builder")["Cook"] == 2
    assert prio(rt, "Chef")["Cook"] == 3
    assert AP.stats().required == "Cook"


def test_required_job_already_staffed_is_left_alone(mod):
    rt, AP = run(mod)
    assert prio(rt, "Chef")["Cook"] == 2     # liked: already covered
    assert prio(rt, "Builder")["Cook"] == 3
    assert AP.stats().required == ""


def test_required_job_falls_back_to_someone_indifferent(mod):
    rt, AP = run(mod, 'Chef.incl.Cooking = "Indifferent"; Builder.incl.Cooking = "Indifferent"')
    cooks = [n for n in ("Medic", "Chef", "Builder") if prio(rt, n)["Cook"] == 2]
    assert cooks == ["Builder"]   # all dislike it: the least loaded still cooks


def test_required_job_counts_unmanaged_survivors(mod):
    rt, AP = mod("Chef.incl.Cooking = nil; Medic.auto_priorities = false; Medic.prio.Cook = 1")
    AP.apply()
    assert AP.stats().required == ""   # Medic (not managed) already cooks at 1


def test_required_job_skips_rule_owned_groups(mod):
    rt, AP = mod('Chef.incl.Cooking = nil; Medic.id = "Emelin"; Medic.auto_priorities = false')
    AP.apply()
    assert prio(rt, "Builder")["Cook"] == 0   # Emelin's job: others off
    assert AP.stats().required == ""


def test_required_jobs_can_be_turned_off(mod):
    rt, AP = mod("Chef.incl.Cooking = nil; CurrentModOptions = { RequiredJobs = false }")
    AP.set("everyone", True)
    AP.apply()
    assert prio(rt, "Builder")["Cook"] == 3


def test_a_fallback_primary_is_never_a_chore(mod):
    # Medic likes only Healing and dislikes every other skill: the old pick was
    # Deliver (no primary on it yet). Now: Construct, a job with a skill.
    rt, AP = run(mod, '''Medic.incl = { Healing = "Interested", Cooking = "Indifferent",
        Farming = "Indifferent", Physical = "Indifferent", Intellectual = "Indifferent" }''')
    assert prio(rt, "Medic")["Construct"] == 1
    assert prio(rt, "Medic")["Deliver"] == 3


def test_a_fallback_primary_prefers_an_unstaffed_job(mod):
    # Medic can't scavenge. Cook is liked by Chef (2); Research has nobody at 1-2.
    rt, AP = run(mod, "Medic.incl.Cooking = nil; Medic.cant = { Scavenging = true }")
    assert prio(rt, "Medic")["Research"] == 1
    assert prio(rt, "Medic")["Cook"] == 3


def test_no_skilled_job_left_means_no_primary(mod):
    rt, AP = run(mod, '''Medic.incl = { Healing = "Interested", Cooking = "Indifferent", Construction = "Indifferent",
        Farming = "Indifferent", Physical = "Indifferent", Intellectual = "Indifferent" }''')
    medic = prio(rt, "Medic")
    assert sorted(g for g, p in medic.items() if p == 1) == ["Heal"]
    assert "10:" not in AP.stats().primaries


# Adds the Plant (Farm) and Craft columns to the colony.
MORE_GROUPS = r"""
ActivityTypes.Planting = { id = "Planting", Skill = "Farming" }
ActivityTypes.Crafting = { id = "Crafting", Skill = "Crafting" }
ActivityGroups.Farm = { SortKey = 80, Activities = { "Planting" } }
ActivityGroups.Craft = { SortKey = 120, Activities = { "Crafting" } }
for _, s in ipairs({ Medic, Chef, Builder }) do s.prio.Farm = 3; s.prio.Craft = 3 end
"""


def test_a_primary_brings_its_skill_family(mod):
    rt, AP = run(mod, MORE_GROUPS)
    chef = prio(rt, "Chef")
    assert chef["Harvest"] == 1 and chef["Farm"] == 1   # both Farming: worked left to right
    assert chef["Cook"] == 2                            # liked, but another skill
    assert AP.stats().primaries.count(":") == 3          # still one primary each


def test_a_primary_brings_its_trait_family(mod):
    # Avid Carpenter links Craft (Crafting) and Construct (Construction).
    # Builder doesn't like building here, so Construct is free.
    rt, AP = run(mod, MORE_GROUPS + 'Medic.traits = { AvidCarpenter = true }; Builder.incl.Construction = nil')
    medic = prio(rt, "Medic")
    assert medic["Construct"] == 1    # primary (leftmost)
    assert medic["Craft"] == 1        # same trait: family


def test_a_family_skips_someone_elses_primary(mod):
    # Construct is Builder's primary: Medic's Avid Carpenter family doesn't
    # double up on it; she keeps it at 2 (Interested).
    rt, AP = run(mod, MORE_GROUPS + 'Medic.traits = { AvidCarpenter = true }')
    medic = prio(rt, "Medic")
    assert prio(rt, "Builder")["Construct"] == 1
    assert medic["Craft"] == 1
    assert medic["Construct"] == 2


def test_families_can_be_turned_off(mod):
    rt, AP = mod(MORE_GROUPS)
    AP.set("everyone", True)
    AP.set("primary_family", False)
    AP.set("linked_groups", "")
    AP.apply()
    assert prio(rt, "Chef")["Farm"] == 2


def test_a_fallback_primary_has_no_family(mod):
    rt, AP = run(mod, MORE_GROUPS)
    medic = prio(rt, "Medic")
    assert sorted(g for g, p in medic.items() if p == 1) == ["Heal", "Scavenge"]


def test_required_job_goes_to_someone_with_the_same_skill(mod):
    # Chef only likes cooking now. Medic (no likes besides Healing) gets Harvest as a
    # fallback primary. Plant (Farm) is required and nobody has it at 1-2:
    # Builder has the least on their plate, but Medic already works Farming.
    rt, AP = mod("CurrentModOptions = { SecondaryJobs = false }; " + MORE_GROUPS + "Chef.incl.Farming = nil")
    AP.set("everyone", True)
    AP.set("linked_groups", "")
    AP.apply()
    assert prio(rt, "Medic")["Harvest"] == 1
    assert prio(rt, "Medic")["Farm"] == 2
    assert prio(rt, "Builder")["Farm"] == 4   # Plant is staffed before coverage runs


def test_everyone_without_a_2_gets_a_secondary_job(mod):
    rt, AP = run(mod)
    assert prio(rt, "Medic")["Research"] == 2    # nobody else on Research
    assert prio(rt, "Builder")["Harvest"] == 2   # all taken: leftmost skilled Normal job
    assert sorted(p for p in prio(rt, "Chef").values()).count(2) == 1   # had Cook 2 already


def test_a_secondary_job_prefers_the_primarys_skill_even_if_staffed(mod):
    # Medic's primary is Scavenge (Physical). Mine (Physical) is already worked by
    # Builder (not managed, at 1); Research is free. Same skill wins.
    rt, AP = run(mod, r"""
ActivityTypes.Mining = { id = "Mining", Skill = "Physical" }
ActivityGroups.Mine = { SortKey = 165, Activities = { "Mining" } }
for _, s in ipairs({ Medic, Chef, Builder }) do s.prio.Mine = 3 end
Builder.auto_priorities = false; Builder.prio.Mine = 1
""")
    assert prio(rt, "Medic")["Mine"] == 2
    assert prio(rt, "Medic")["Research"] != 2


def test_a_secondary_job_prefers_the_primarys_skill(mod):
    # Medic's primary is Scavenge (Physical). Mine (Physical) and Research are both
    # unstaffed; Mine sits right of Research, but shares the skill.
    rt, AP = run(mod, r"""
ActivityTypes.Mining = { id = "Mining", Skill = "Physical" }
ActivityGroups.Mine = { SortKey = 165, Activities = { "Mining" } }
for _, s in ipairs({ Medic, Chef, Builder }) do s.prio.Mine = 3 end
""")
    assert prio(rt, "Medic")["Scavenge"] == 1
    assert prio(rt, "Medic")["Mine"] == 2
    assert prio(rt, "Medic")["Research"] != 2


def test_a_secondary_job_is_never_a_disliked_job_or_a_chore(mod):
    rt, AP = run(mod)
    assert prio(rt, "Builder")["Research"] == 0   # Indifferent: stays off
    assert prio(rt, "Builder")["Deliver"] == 3


def test_secondary_jobs_can_be_turned_off(mod):
    rt, AP = run(mod, "CurrentModOptions = { SecondaryJobs = false }")
    assert prio(rt, "Builder")["Harvest"] == 4


HANDLE = r"""
ActivityTypes.Rescuing = { id = "Rescuing" }
ActivityGroups.Handle = { SortKey = 20, Activities = { "Rescuing" } }
for _, s in ipairs({ Medic, Chef, Builder }) do s.prio.Handle = 3 end
"""


def test_handle_is_2_for_everyone(mod):
    rt, AP = run(mod, HANDLE)
    for name in EXPECTED:
        assert prio(rt, name)["Handle"] == 2, name


def test_handle_at_2_does_not_replace_a_secondary_job(mod):
    rt, AP = run(mod, HANDLE)
    assert prio(rt, "Builder")["Harvest"] == 2   # still gets a secondary
    assert prio(rt, "Medic")["Research"] == 2


def test_handle_priority_is_an_option(mod):
    rt, AP = run(mod, HANDLE + "CurrentModOptions = { HandlePriority = 3 }")
    assert prio(rt, "Medic")["Handle"] == 3


def test_harvest_and_plant_share_a_primary(mod):
    # Families off: only the link brings Plant up with Chef's Harvest.
    rt, AP = mod(MORE_GROUPS)
    AP.set("everyone", True)
    AP.set("primary_family", False)
    AP.apply()
    assert prio(rt, "Chef")["Harvest"] == 1
    assert prio(rt, "Chef")["Farm"] == 1


def test_a_fallback_harvest_primary_brings_plant(mod):
    rt, AP = run(mod, "CurrentModOptions = { SecondaryJobs = false }; " + MORE_GROUPS + "Chef.incl.Farming = nil")
    assert prio(rt, "Medic")["Harvest"] == 1
    assert prio(rt, "Medic")["Farm"] == 1
    assert prio(rt, "Builder")["Farm"] == 4   # Plant is staffed: no coverage or required job


def test_a_linked_job_they_dislike_is_not_raised(mod):
    # Medic dislikes planting only (an Avid Farmer-style split is the only way
    # the two columns differ in preference): Plant stays off.
    rt, AP = run(mod, "CurrentModOptions = { SecondaryJobs = false }; " + MORE_GROUPS + r"""
Chef.incl.Farming = nil
ActivityTypes.Planting.Skill = "Botany"
Medic.incl.Botany = "Indifferent"
""")
    assert prio(rt, "Medic")["Harvest"] == 1
    assert prio(rt, "Medic")["Farm"] == 0


def test_a_secondary_harvest_brings_plant(mod):
    # Builder's secondary is Harvest in the base colony; Plant comes with it.
    rt, AP = run(mod, MORE_GROUPS + "Chef.incl.Farming = nil; Chef.incl.Cooking = 'Interested'")
    builder = prio(rt, "Builder")
    assert builder["Harvest"] == builder["Farm"] == 2


def test_same_skill_secondaries_are_picked_before_unstaffed_ones(mod):
    # Builder is first in the list and has nothing sharing Construction, so the
    # unstaffed Mine would be theirs; but Mine shares Physical with Medic's
    # Scavenge primary. Medic takes it in the first round; Builder picks another.
    rt, AP = run(mod, r"""
ActivityTypes.Mining = { id = "Mining", Skill = "Physical" }
ActivityGroups.Mine = { SortKey = 100, Activities = { "Mining" } }
for _, s in ipairs({ Medic, Chef, Builder }) do s.prio.Mine = 3 end
UIPlayer.labels.Survivors = { Builder, Medic, Chef }
""")
    assert prio(rt, "Medic")["Scavenge"] == 1
    assert prio(rt, "Medic")["Mine"] == 2
    assert prio(rt, "Builder")["Mine"] != 2
    assert prio(rt, "Builder")["Harvest"] == 2


def test_observe_and_research_share_a_rank(mod):
    # Medic's secondary (second round, leftmost unstaffed) is Observe; Research
    # comes with it.
    rt, AP = run(mod, r"""
ActivityTypes.Observing = { id = "Observing", Skill = "Intellectual" }
ActivityGroups.Observe = { SortKey = 150, Activities = { "Observing" } }
for _, s in ipairs({ Medic, Chef, Builder }) do s.prio.Observe = 3 end
""")
    assert prio(rt, "Medic")["Observe"] == 2
    assert prio(rt, "Medic")["Research"] == 2


def test_a_required_job_counts_as_the_secondary(mod):
    # Nobody likes cooking: the required sweep gives Cook 2 to someone, and that
    # is their 2. They get no other secondary job on top.
    rt, AP = run(mod, "Chef.incl.Cooking = nil")
    assert "Cook" in AP.stats().required
    cooks = [n for n in EXPECTED if prio(rt, n)["Cook"] == 2]
    assert len(cooks) == 1
    twos = [g for g, p in prio(rt, cooks[0]).items() if p == 2 and g not in ("Heal", "Handle", "Deliver")]
    assert twos == ["Cook"]



LAARA_RITA = MORE_GROUPS + r"""
ActivityTypes.Ranching = { id = "Ranching", Skill = "Farming" }
ActivityGroups.Ranch = { SortKey = 70, Activities = { "Ranching" } }
for _, s in ipairs({ Medic, Chef, Builder }) do s.prio.Ranch = 3 end
-- Medic is Laara: no likes, Avid Farmer (Harvest + Plant). Chef is Rita: likes
-- only Farming. Medic has fewer likes, so picks first.
Medic.incl.Healing = nil
Medic.traits = { AvidFarmer = true }
Chef.incl.Cooking = nil
"""


def test_a_second_farmer_does_not_double_up(mod):
    rt, AP = run(mod, LAARA_RITA)
    laara, rita = prio(rt, "Medic"), prio(rt, "Chef")
    assert laara["Harvest"] == laara["Farm"] == 1
    assert rita["Ranch"] == 1                       # the farming job left over
    assert rita["Harvest"] == rita["Farm"] == 2     # liked, but Laara's: backup


def test_a_same_skill_secondary_skips_someone_elses_primary(mod):
    rt, AP = run(mod, LAARA_RITA)
    laara = prio(rt, "Medic")
    assert laara["Ranch"] != 2                      # Ranch is Rita's primary
    assert sum(1 for g, p in laara.items() if p == 2 and g not in ("Heal", "Handle")) == 1


THREE_SCIENTISTS = r"""
ActivityTypes.Observing = { id = "Observing", Skill = "Intellectual" }
ActivityGroups.Observe = { SortKey = 150, Activities = { "Observing" } }
for _, s in ipairs({ Medic, Chef, Builder }) do
  s.prio.Observe = 3
  s.incl = { Intellectual = "Interested" }
end
"""


def test_liked_jobs_all_taken_means_a_fallback_primary(mod):
    rt, AP = run(mod, THREE_SCIENTISTS)
    rows = {n: prio(rt, n) for n in EXPECTED}
    scientists = [n for n, r in rows.items() if r["Research"] == 1]
    assert scientists == ["Medic"]                  # first in the list keeps science
    for n in ("Chef", "Builder"):
        assert rows[n]["Observe"] == rows[n]["Research"] == 2   # liked: backup
    primaries = dict(p.split(":") for p in AP.stats().primaries.split(","))
    assert len(set(primaries.values())) == 3        # three different primaries
    for gid in primaries.values():
        assert gid not in ("Handle", "Deliver", "Heal")


def test_doubles_up_only_without_any_fallback(mod):
    # Chef can do nothing but science: with no Normal job to fall back on, they
    # still get a primary among their liked jobs.
    rt, AP = run(mod, THREE_SCIENTISTS + r"""
Chef.cant = {}
for _, g in ipairs({ "Repair", "Construction", "Harvesting", "Scavenging", "Cooking" }) do Chef.cant[g] = true end
""")
    assert prio(rt, "Chef")["Research"] == 1 or prio(rt, "Chef")["Observe"] == 1


def test_natural_curiosity_means_observe_and_research(mod):
    # Rita: likes Farming, Natural Curiosity. Ranch stays her primary (leftmost);
    # science comes in at 2 as a liked job.
    rt, AP = run(mod, LAARA_RITA + r"""
ActivityTypes.Observing = { id = "Observing", Skill = "Intellectual" }
ActivityGroups.Observe = { SortKey = 150, Activities = { "Observing" } }
for _, s in ipairs({ Medic, Chef, Builder }) do s.prio.Observe = 3 end
Chef.traits = { NaturalCuriosity = true }
""")
    rita = prio(rt, "Chef")
    assert rita["Ranch"] == 1
    assert rita["Observe"] == rita["Research"] == 2
