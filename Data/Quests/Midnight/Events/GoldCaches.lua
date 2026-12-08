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
