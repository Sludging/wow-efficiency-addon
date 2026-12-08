-- Get the addon name and namespace passed by WoW when loading the file
local addonName, addonNamespace = select(1, ...), select(2, ...)

if not addonNamespace.Edition.collectors['Quests'] then
    return
end

-- Get the main addon object
---@type WoWEfficiency_Addon
local WoWEfficiency = LibStub('AceAddon-3.0'):GetAddon(addonName)

-- Fetch shared functionality
---@type WoWEfficiency_Debug
local Debug = WoWEfficiency:GetModule('Debug')
---@type WoWEfficiency_DB
local db = WoWEfficiency:GetModule('DB')

-- Get table utilities from addon namespace (loaded by Utils/Table.lua)
local Table = addonNamespace.Utils and addonNamespace.Utils.Table
local QuestConfig = addonNamespace.Edition.quests

-- Upvalue global functions
local CQL_IsQuestFlaggedCompleted = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
local CQL_IsWorldQuest = C_QuestLog and C_QuestLog.IsWorldQuest
local CQL_IsOnQuest = C_QuestLog and C_QuestLog.IsOnQuest
local CTQ_GetQuestTimeLeftSeconds = C_TaskQuest and C_TaskQuest.GetQuestTimeLeftSeconds

-- Unity Against the Void wrapper (93744) + 17 sub-quests share one QuestV2 UniqueBitFlag (67601),
-- so completion flags are ambiguous across Unity sub-quests; Trailing Xal'atath (98172) has its own flag.
local SILVERMOON_META_WRAPPER_ID = 93744
local TRAILING_XALATATH_ID = 98172

-- Define the module
---@class WoWEfficiency_Quests: AceModule, AceEvent-3.0, AceBucket-3.0
---@field UpdateAllTrackedQuests fun(self: WoWEfficiency_Quests)
---@field UpdateActiveWorldQuests fun(self: WoWEfficiency_Quests)
---@field UpdateActiveWeeklyMeta fun(self: WoWEfficiency_Quests)
---@field TrackedQuestIDs table @List of quest IDs to track
local Module = WoWEfficiency:NewModule('Quests', "AceBucket-3.0")

function Module:OnInitialize()
    Debug:DebugPrint("Quest Module" .. " Initialized.")
end

function Module:OnEnable()
    Debug:DebugPrint("Quest Module" .. " Enabled.")

    -- Register events
    self:RegisterBucketEvent(
        ---@diagnostic disable-next-line: param-type-mismatch 
        {
            "PLAYER_ENTERING_WORLD",
            --'QUEST_LOG_UPDATE', -- spammy quest log updates
            'QUEST_COMPLETE',
            'QUEST_FINISHED',
            'QUEST_TURNED_IN',
            'ITEM_PUSH',        -- tracking quests
            'LOOT_CLOSED',      -- tracking quests
            'SHOW_LOOT_TOAST',  -- tracking quests
        },
        3,
        "UpdateAllTrackedQuests"
    )

end

-- Checks all quests in the trackedQuestIDs list and updates the database
function Module:UpdateAllTrackedQuests()
    local playerLevel = UnitLevel("player")
    if playerLevel < QuestConfig.minLevel then
        return
    end
    -- TODO: Don't track characters that don't have the required professions?

    Debug:DebugPrint("Updating all tracked quests.")
    -- Ensure Constants and the quest list exist before proceeding
    if not self.Constants or not self.Constants.TrackedQuestIDs then
        Debug:DebugPrint("!!! ERROR: UpdateAllTrackedQuests cannot run because Constants are not loaded.")
        return -- Exit the function early
    end
    -- An empty selection collected nothing and must not update quest freshness.
    if #self.Constants.TrackedQuestIDs == 0 then
        return
    end
    -- Ensure DB character profile is loaded
    if not db:IsCharDBReady() then
        -- This might happen if the check runs too early.
        Debug:DebugPrint("!!! WARNING: UpdateAllTrackedQuests cannot run because self.db.char is not ready.")
        return -- Exit the function early
    end

    local completedQuestsDB = db:GetCharDBKey("completedQuests")

    -- Access the quest list from self.Constants
    for _, questID in ipairs(self.Constants.TrackedQuestIDs) do
        -- Ensure questID is valid before checking
        if type(questID) == "number" and questID > 0 then
            -- TODO: Investigate but I think this comes back as false during logout.
            local isCompleted = CQL_IsQuestFlaggedCompleted(questID)

            if isCompleted then
                if not completedQuestsDB[questID] then
                    completedQuestsDB[questID] = true
                    Debug:DebugPrint("Quest " .. questID .. " marked as complete.")
                end
            end
        else
            Debug:DebugPrint("!!! WARNING: Invalid quest ID found in TrackedQuestIDs list: " .. tostring(questID))
        end
    end
    
    db:UpdateCharDBKey("completedQuests", completedQuestsDB)

    self:UpdateActiveWorldQuests()
    self:UpdateActiveWeeklyMeta()

    Debug:DebugPrint("Quest tracking ended.")
end

-- Scans tracked rotating World Quests, records active expiration times, and prunes expired entries.
function Module:UpdateActiveWorldQuests()
    if not CQL_IsWorldQuest or not CTQ_GetQuestTimeLeftSeconds then
        return
    end
    if not self.Constants or not self.Constants.RotatingWorldQuestIDs or #self.Constants.RotatingWorldQuestIDs == 0 then
        return
    end

    local database = db:GetDB()
    if not database or not database.global then
        return
    end

    local globalDB = database.global
    local now = GetServerTime()

    if type(globalDB.activeWorldQuests) ~= "table" then
        globalDB.activeWorldQuests = {}
    end
    local activeWorldQuests = globalDB.activeWorldQuests

    -- Prune expired or invalid entries
    for questID, expiresAt in pairs(activeWorldQuests) do
        if type(expiresAt) ~= "number" or expiresAt <= now then
            activeWorldQuests[questID] = nil
        end
    end

    -- Scan tracked rotating World Quests
    for _, questID in ipairs(self.Constants.RotatingWorldQuestIDs) do
        if type(questID) == "number" and questID > 0 then
            if CQL_IsWorldQuest(questID) then
                local timeLeft = CTQ_GetQuestTimeLeftSeconds(questID)
                if type(timeLeft) == "number" and timeLeft > 0 then
                    activeWorldQuests[questID] = now + timeLeft
                end
            end
        end
    end

    db:TrackGlobalLastUpdated("activeWorldQuests")
end

-- Passively detects the active Silvermoon weekly meta quest from quest log or completion flags.
function Module:UpdateActiveWeeklyMeta()
    if not CQL_IsOnQuest and not CQL_IsQuestFlaggedCompleted then
        return
    end
    if not self.Constants or not self.Constants.SilvermoonMetaQuestIDs or #self.Constants.SilvermoonMetaQuestIDs == 0 then
        return
    end

    local database = db:GetDB()
    if not database or not database.global then
        return
    end

    local globalDB = database.global
    local specificID = nil
    local wrapperDetected = false

    for _, questID in ipairs(self.Constants.SilvermoonMetaQuestIDs) do
        if type(questID) == "number" and questID > 0 then
            local isOnQuest = CQL_IsOnQuest and CQL_IsOnQuest(questID)
            local isCompleted = CQL_IsQuestFlaggedCompleted and CQL_IsQuestFlaggedCompleted(questID)
            if isOnQuest then
                if questID == SILVERMOON_META_WRAPPER_ID then
                    wrapperDetected = true
                elseif not specificID then
                    specificID = questID
                end
            elseif isCompleted then
                if questID == TRAILING_XALATATH_ID then
                    specificID = specificID or questID
                else
                    -- All Unity Against the Void IDs share UniqueBitFlag 67601, so completion alone
                    -- proves Unity Against the Void without identifying a specific sub-quest.
                    wrapperDetected = true
                end
            end
        end
    end

    local detectedID = specificID or (wrapperDetected and SILVERMOON_META_WRAPPER_ID) or nil
    if not detectedID then
        return
    end

    local existing = globalDB.activeWeeklyMeta
    local existingIsSpecific = type(existing) == "table"
        and type(existing.questID) == "number"
        and existing.questID ~= SILVERMOON_META_WRAPPER_ID

    -- Never downgrade a previously detected specific sub-quest back to the generic wrapper.
    if detectedID == SILVERMOON_META_WRAPPER_ID and existingIsSpecific then
        return
    end

    globalDB.activeWeeklyMeta = {
        questID = detectedID,
        detectedAt = GetServerTime(),
    }
    db:TrackGlobalLastUpdated("activeWeeklyMeta")
end

-------------------------------------------------
--- Constants
-------------------------------------------------

-- Select content tables by reference once, after all quest data has loaded.
local function SelectQuestContent(root)
    local selected = {}
    if root then
        for _, contentKey in ipairs(QuestConfig.contentKeys) do
            selected[contentKey] = root[contentKey]
        end
    end
    return selected
end

-- Structure: GroupName = { ContentKey = { Topic = { Category = { questIDs } } } }
local StructuredQuests = {
    Professions = SelectQuestContent(addonNamespace.ProfessionQuests),
    Delves = SelectQuestContent(addonNamespace.DelveQuests),
    Events = SelectQuestContent(addonNamespace.EventQuests)
}

-- Flatten the quest structure and create constants
local flattenedQuests = {}
local rotatingWorldQuests = {}
local silvermoonMetaQuests = {}
if Table and Table.FlattenQuestIDs then
    flattenedQuests = Table:FlattenQuestIDs(StructuredQuests)

    local midnightEvents = StructuredQuests.Events and StructuredQuests.Events.Midnight
    if midnightEvents then
        local goldCaches = midnightEvents.GoldCaches
        local worldBosses = midnightEvents.WorldBosses
        rotatingWorldQuests = Table:FlattenQuestIDs({
            goldCaches and goldCaches.SpecialAssignments,
            goldCaches and goldCaches.CoiledIsleSpecialAssignments,
            worldBosses and worldBosses.Weekly,
        })
        silvermoonMetaQuests = Table:FlattenQuestIDs(goldCaches and goldCaches.SilvermoonMeta)
    end
end

Module.Constants = {
    -- Flatten the structured quest data into the required format
    TrackedQuestIDs = flattenedQuests,

    -- Rotating World Quest IDs scanned for per-region active rotation detection
    RotatingWorldQuestIDs = rotatingWorldQuests,

    -- Silvermoon weekly meta quest IDs scanned for passive active-week detection
    SilvermoonMetaQuestIDs = silvermoonMetaQuests,

    -- Expose the structured data for easier access if needed
    StructuredQuests = StructuredQuests
}
