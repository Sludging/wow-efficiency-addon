-- Get the addon namespace
local _, WowEfficiency = ...

-- Initialize the EventQuests table if it doesn't exist
WowEfficiency.EventQuests = WowEfficiency.EventQuests or {}
WowEfficiency.EventQuests.Midnight = WowEfficiency.EventQuests.Midnight or {}

-- Midnight Patch 12.1.7 weekly Gold Cache quest IDs
WowEfficiency.EventQuests.Midnight.GoldCaches = {
    -- Abundant Offerings
    Abundance = {
        89507,
    },
    -- Fortify the Runestones (Magisters, Blood Knights, Farstriders, Shades of the Row)
    SaltherilsSoiree = {
        90573,
        90574,
        90575,
        90576,
    },
    -- Midnight 12.0 base-zone Special Assignments
    SpecialAssignments = {
        91390,
        91796,
        92063,
        92139,
        92145,
        93013,
        93244,
        93438,
    },
    -- Midnight 12.1 Coiled Isle Special Assignments (Wraith Wrath, Demand and Supply, Face the Swarm)
    CoiledIsleSpecialAssignments = {
        95918,
        95921,
        95922,
    },
    -- Unity Against the Void wrapper (93744) + 17 sub-quests + Trailing Xal'atath (98172)
    SilvermoonMeta = {
        93744,
        93766,
        93767,
        93769,
        93889,
        93890,
        93891,
        93892,
        93909,
        93910,
        93911,
        93912,
        93913,
        94457,
        95842,
        95843,
        96727,
        98232,
        98172,
    },
}

-- Midnight Gold Cache container itemID -> website taskId mapping (DB2 ItemSparse 12.1.7)
WowEfficiency.GoldCacheItems = {
    -- Abundance: Overflowing Abundant Satchel
    [263466] = "gold-cache-abundance",
    [268488] = "gold-cache-abundance",
    [269702] = "gold-cache-abundance",
    [279523] = "gold-cache-abundance",
    -- Saltheril's Soirée: Surplus Bag of Party Favors
    [263465] = "gold-cache-soiree",
    [268489] = "gold-cache-soiree",
    [269701] = "gold-cache-soiree",
    [279522] = "gold-cache-soiree",
    -- Midnight Special Assignments: Fabled Veteran's Cache
    [260193] = "gold-cache-special-assignments",
    [279520] = "gold-cache-special-assignments",
    -- Silvermoon Weekly Meta: Apex Cache
    [254677] = "gold-cache-silvermoon-meta",
    [268490] = "gold-cache-silvermoon-meta",
    [279527] = "gold-cache-silvermoon-meta",
    -- Coiled Isle Special Assignment: Fabled Coiled Isle Veteran's Cache
    [282183] = "gold-cache-coiled-isle-sa",
}

-- Per-task weekly allowance config for recording actual cache/quest gold earned this week
local gc = WowEfficiency.EventQuests.Midnight.GoldCaches
WowEfficiency.GoldCacheTasks = {
    ["gold-cache-abundance"] = { maxPerWeek = 1, questIDs = gc.Abundance },
    ["gold-cache-soiree"] = { maxPerWeek = 1, questIDs = gc.SaltherilsSoiree },
    ["gold-cache-special-assignments"] = { maxPerWeek = 2, questIDs = gc.SpecialAssignments },
    ["gold-cache-silvermoon-meta"] = { maxPerWeek = 1, questIDs = gc.SilvermoonMeta },
    ["gold-cache-coiled-isle-sa"] = { maxPerWeek = 1, questIDs = gc.CoiledIsleSpecialAssignments },
}

-- Locked Special Assignment padlock WQ ID -> main Special Assignment quest ID
-- Allows activeWorldQuests detection before a character completes the 3-WQ zone unlock.
WowEfficiency.SpecialAssignmentUnlockQuests = {
    -- Midnight 12.0 base-zone Special Assignments
    [94865] = 91390, -- What Remains of a Temple Broken
    [94866] = 91796, -- Ours Once More!
    [94390] = 92063, -- A Hunter's Regret
    [95435] = 92139, -- Shade and Claw
    [92848] = 92145, -- The Grand Magister's Drink
    [94391] = 93013, -- Push Back the Light
    [94795] = 93244, -- Agents of the Shield
    [94743] = 93438, -- Precision Excision
    -- Midnight 12.1 Coiled Isle Special Assignments
    [96307] = 95918, -- Wraith Wrath
    [96492] = 95921, -- Demand and Supply
    [96029] = 95922, -- Face the Swarm
}
