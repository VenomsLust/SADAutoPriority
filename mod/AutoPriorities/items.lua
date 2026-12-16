return {
PlaceObj('ModItemCode', {
	'name', "AutoPriorities",
	'CodeFileName', "Code/AutoPriorities.lua",
}),
PlaceObj('ModItemCode', {
	'name', "Scoring",
	'CodeFileName', "Code/Scoring.lua",
}),
PlaceObj('ModItemCode', {
	'name', "Needs",
	'CodeFileName', "Code/Needs.lua",
}),
PlaceObj('ModItemCode', {
	'name', "Rules",
	'CodeFileName', "Code/Rules.lua",
}),
PlaceObj('ModItemCode', {
	'name', "Apply",
	'CodeFileName', "Code/Apply.lua",
}),
PlaceObj('ModItemOptionToggle', {
	'name', "Everyone",
	'DisplayName', "Manage every survivor",
	'Help', "Set priorities for every survivor, not just those with Auto priorities checked.",
	'DefaultValue', false,
}),
PlaceObj('ModItemOptionToggle', {
	'name', "ReactToNeeds",
	'DisplayName', "React to colony needs",
	'Help', "Raise Cook and Harvest when food runs low.",
	'DefaultValue', true,
}),
PlaceObj('ModItemOptionNumber', {
	'name', "UpdateHours",
	'DisplayName', "Update every (game hours)",
	'Help', "How often priorities are set again.",
	'DefaultValue', 2,
	'MinValue', 1,
	'MaxValue', 24,
}),
PlaceObj('ModItemOptionNumber', {
	'name', "CoveragePriority",
	'DisplayName', "Every job covered at",
	'Help', "Every job gets at least one survivor at this priority or better (1 is highest).",
	'DefaultValue', 3,
	'MinValue', 1,
	'MaxValue', 5,
}),
PlaceObj('ModItemOptionToggle', {
	'name', "EmelinOnlyCook",
	'DisplayName', "Emelin is the only cook",
	'Help', "When Emelin is in the colony, she cooks at priority 1 and cooking is off for every other managed survivor.",
	'DefaultValue', true,
}),
PlaceObj('ModItemOptionToggle', {
	'name', "KenOnlyScavenger",
	'DisplayName', "Ken is the only scavenger",
	'Help', "When Ken is in the colony, he scavenges at priority 1 and scavenging is off for every other managed survivor.",
	'DefaultValue', true,
}),
PlaceObj('ModItemOptionToggle', {
	'name', "IndifferentOff",
	'DisplayName', "Turn off disliked jobs",
	'Help', "Jobs a survivor is Indifferent to (they lose happiness doing them) are turned off, unless the job is critical (Heal, Handle, Construct, Cook, Deliver); critical ones go last instead.",
	'DefaultValue', true,
}),
}
