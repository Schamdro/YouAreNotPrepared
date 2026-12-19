local ADDON, ns = ...

local CAPITAL = "Any capital city"

-- { name, aura IDs with the lowest rank first, "party" (the caster's raid subgroup) or "self" (the caster only) }
local CLASS = {
	PRIEST = {
		{ "Power Word: Fortitude", { 1243, 1244, 1245, 2791, 10937, 10938 } },
		{ "Prayer of Fortitude", { 21562, 21564 } },
		{ "Divine Spirit", { 14752, 14818, 14819, 27841 } },
		{ "Prayer of Spirit", { 27681 } },
		{ "Shadow Protection", { 976, 10957, 10958 } },
		{ "Prayer of Shadow Protection", { 27683 } },
		{ "Fear Ward", { 6346 } },
		{ "Inner Fire", { 588, 7128, 602, 1006, 10951, 10952 }, "self" },
		{ "Shadowguard", { 18137, 19308, 19309, 19310, 19311, 19312 }, "self" },
		{ "Touch of Weakness", { 2652, 19261, 19262, 19264, 19265, 19266 }, "self" },
		{ "Shadowform", { 15473 }, "self" },
	},
	MAGE = {
		{ "Arcane Intellect", { 1459, 1460, 1461, 10156, 10157 } },
		{ "Arcane Brilliance", { 23028 } },
		{ "Amplify Magic", { 1008, 8455, 10169, 10170 } },
		{ "Dampen Magic", { 604, 8450, 8451, 10173, 10174 } },
		{ "Frost Armor", { 168, 7300, 7301 }, "self" },
		{ "Ice Armor", { 7302, 7320, 10219, 10220 }, "self" },
		{ "Mage Armor", { 6117, 22782, 22783 }, "self" },
	},
	DRUID = {
		{ "Mark of the Wild", { 1126, 5232, 6756, 5234, 8907, 9884, 9885 } },
		{ "Gift of the Wild", { 21849, 21850 } },
		{ "Thorns", { 467, 782, 1075, 8914, 9756, 9910 } },
		{ "Leader of the Pack", { 24932 } },
		{ "Moonkin Aura", { 24907 } },
	},
	PALADIN = {
		{ "Blessing of Might", { 19740, 19834, 19835, 19836, 19837, 19838, 25291 } },
		{ "Greater Blessing of Might", { 25782, 25916 } },
		{ "Blessing of Wisdom", { 19742, 19850, 19852, 19853, 19854, 25290 } },
		{ "Greater Blessing of Wisdom", { 25894, 25918 } },
		{ "Blessing of Kings", { 20217 } },
		{ "Greater Blessing of Kings", { 25898 } },
		{ "Devotion Aura", { 465, 10290, 643, 10291, 1032, 10292, 10293 }, "party" },
		{ "Retribution Aura", { 7294, 10298, 10299, 10300, 10301 }, "party" },
		{ "Concentration Aura", { 19746 }, "party" },
		{ "Shadow Resistance Aura", { 19876, 19895, 19896 } },
		{ "Frost Resistance Aura", { 19888, 19897, 19898 } },
		{ "Fire Resistance Aura", { 19891, 19899, 19900 } },
		{ "Oath of Light", { 1328548 } },
		{ "Righteous Fury", { 25780 }, "self" },
	},
	SHAMAN = {
		{ "Strength of Earth Totem", { 8076, 8162, 8163, 10441, 25362 } },
		{ "Stoneskin Totem", { 8072, 8156, 8157, 10403, 10404, 10405 }, "party" },
		{ "Grace of Air Totem", { 8836, 10626, 25360 } },
		{ "Windfury Totem", { 8515, 10609, 10612 } },
		{ "Flametongue Totem", { 8230, 8250, 10521, 15036 } },
		{ "Mana Spring Totem", { 5677, 10491, 10493, 10494 }, "party" },
		{ "Fire Resistance Totem", { 8185, 10534, 10535 } },
		{ "Frost Resistance Totem", { 8182, 10476, 10477 } },
		{ "Nature Resistance Totem", { 10596, 10598, 10599 } },
		{ "Windwall Totem", { 15108, 15109, 15110 }, "party" },
		{ "Water Walking", { 546 } },
		{ "Water Breathing", { 131 } },
		{ "Lightning Shield", { 324, 325, 905, 945, 8134, 10431, 10432 }, "self" },
		{ "Water Shield", { 408510 }, "self" },
	},
	WARRIOR = {
		{ "Battle Shout", { 6673, 5242, 6192, 11549, 11550, 11551, 25289 } },
	},
	HUNTER = {
		{ "Trueshot Aura", { 1299346, 1299348, 19506, 20905, 20906 } },
		{ "Aspect of the Pack", { 13159 }, "party" },
		{ "Aspect of the Wild", { 20043, 20190 } },
		{ "Aspect of the Hawk", { 13165, 14318, 14319, 14320, 14321, 14322 }, "self" },
		{ "Aspect of the Monkey", { 13163 }, "self" },
		{ "Aspect of the Cheetah", { 5118 }, "self" },
		{ "Aspect of the Beast", { 13161, 1299445, 1299446, 1299447 }, "self" },
	},
	WARLOCK = {
		{ "Blood Pact", { 6307, 7804, 7805, 11766, 11767 }, "party" },
		{ "Paranoia", { 19480 }, "party" },
		{ "Fire Shield", { 2947, 8316, 8317, 11770, 11771 } },
		{ "Demonic Pact", { 425467 } },
		{ "Soulstone Resurrection", { 20707, 20762, 20763, 20764, 20765 } },
		{ "Unending Breath", { 5697 } },
		{ "Detect Invisibility", { 132, 2970, 11743 } },
		{ "Demon Skin", { 687, 696 }, "self" },
		{ "Demon Armor", { 706, 1086, 11733, 11734, 11735 }, "self" },
	},
}

local WORLD = {
	{ "Rallying Cry of the Dragonslayer", 22888, CAPITAL },
	{ "Warchief's Blessing", 16609, CAPITAL },
	{ "Might of Stormwind", 460939, CAPITAL },
	{ "Songflower Serenade", 15366, "Felwood" },
	{ "Fengus' Ferocity", 22817, "Dire Maul North" },
	{ "Mol'dar's Moxie", 22818, "Dire Maul North" },
	{ "Slip'kik's Savvy", 22820, "Dire Maul North" },
	{ "Sayge's Dark Fortune of Strength", 23735, "Darkmoon Faire" },
	{ "Sayge's Dark Fortune of Agility", 23736, "Darkmoon Faire" },
	{ "Sayge's Dark Fortune of Stamina", 23737, "Darkmoon Faire" },
	{ "Sayge's Dark Fortune of Spirit", 23738, "Darkmoon Faire" },
	{ "Sayge's Dark Fortune of Intelligence", 23766, "Darkmoon Faire" },
	{ "Sayge's Dark Fortune of Armor", 23767, "Darkmoon Faire" },
	{ "Sayge's Dark Fortune of Damage", 23768, "Darkmoon Faire" },
	{ "Sayge's Dark Fortune of Resistance", 23769, "Darkmoon Faire" },
	{ "Spirit of Zandalar", 24425, "Yojamba Isle" },
	{ "Blessing of Blackfathom", 8733, "Blackfathom Deeps" },
}

local ITEMS = {
	WARLOCK = { 5512, 5511, 5509, 5510, 9421, 5232, 16892, 16893, 16895, 16896 },
	MAGE = { 5350, 2288, 2136, 3772, 8077, 8078, 8079, 231778, 5349, 1113, 1114, 1487, 8075, 8076, 22895 },
}

-- 1229519 is the crit aura of a camp chair, not a buff of the list.
local groups = {
	STAMINA = { 1243, 21562 },
	SPIRIT = { 14752, 27681 },
	INTELLECT = { 1459, 23028 },
	WILD = { 1126, 21849 },
	SHADOW_PROTECTION = { 976, 27683 },
	MIGHT = { 19740, 25782 },
	WISDOM = { 19742, 25894 },
	KINGS = { 20217, 25898 },
	FIRE_RESISTANCE = { 19891, 8185 },
	FROST_RESISTANCE = { 19888, 8182 },
	AMPLIFY_DAMPEN = { 1008, 604 },
	CRIT_PACK = { 24932, 1229519 },
	CRIT_MOONKIN = { 24907, 1229519 },
	REND = { 16609, 460939 },
	SAYGE = { 23735, 23736, 23737, 23738, 23766, 23767, 23768, 23769 },
}

local buffs, items = {}, {}
for class, list in pairs(CLASS) do
	for _, b in ipairs(list) do
		buffs[b[2][1]] = { name = b[1], class = class, spells = b[2], self = b[3] == "self" or nil, party = b[3] == "party" or nil }
	end
end
for _, w in ipairs(WORLD) do
	buffs[w[2]] = { name = w[1], world = true, where = w[3], spells = { w[2] } }
end
for class, ids in pairs(ITEMS) do
	for _, id in ipairs(ids) do items[id] = class end
end
for key, keys in pairs(groups) do
	for _, k in ipairs(keys) do
		if buffs[k] then buffs[k].group = key end
	end
end

ns.BuffData = { buffs = buffs, groups = groups, items = items }
