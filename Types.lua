---@meta -- Indicate this file is for metadata/types only

---@class WoWEfficiency_Addon: AceAddon, AceConsole-3.0, AceEvent-3.0
---@field OnInitialize fun(self: WoWEfficiency_Addon)
---@field OnEnable fun(self: WoWEfficiency_Addon)
---@field ChatCommand fun(self: WoWEfficiency_Addon, input: string)
local WoWEfficiency_Addon = {} -- Dummy table often helps tools

---@class WoWEfficiency_ActiveWeeklyMeta
---@field questID number
---@field detectedAt number

---@alias WoWEfficiency_ActiveWorldQuests table<number, number>

---@class WoWEfficiency_WeeklyGoldEarnedEntry
---@field money number
---@field itemID number
---@field lootedAt number

---@class WoWEfficiency_WeeklyGoldEarnedTask
---@field entries WoWEfficiency_WeeklyGoldEarnedEntry[]
---@field questMoney number
