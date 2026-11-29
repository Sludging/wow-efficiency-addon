-- Get the addon namespace
local _, WowEfficiency = ...

-- Initialize the EventQuests table if it doesn't exist
WowEfficiency.EventQuests = WowEfficiency.EventQuests or {}
WowEfficiency.EventQuests.TWW = WowEfficiency.EventQuests.TWW or {}

-- Weekly World Boss completion quests
WowEfficiency.EventQuests.TWW.WorldBosses = {
    Weekly = {
        81624, -- Orta, the Broken Mountain
        81630, -- Kordac, the Dormant Protector
        81653, -- Shurrai, Atrocity of the Undersea
        82653, -- Aggregation of Horrors
        85088, -- The Gobfather
        87354, -- Reshanor, The Untethered
    },
}
