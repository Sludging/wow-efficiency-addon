-- Get the addon namespace
local _, WowEfficiency = ...

-- Initialize the EventQuests table if it doesn't exist
WowEfficiency.EventQuests = WowEfficiency.EventQuests or {}
WowEfficiency.EventQuests.Midnight = WowEfficiency.EventQuests.Midnight or {}

-- Weekly World Boss completion quests
WowEfficiency.EventQuests.Midnight.WorldBosses = {
    Weekly = {
        92034, -- Thorm'belan
        92123, -- Cragpine
        92560, -- Lu'ashal
        92636, -- Predaxas
    },
}
