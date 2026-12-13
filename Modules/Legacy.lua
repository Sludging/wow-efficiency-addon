local addonName, addonNamespace = ...

if not addonNamespace.Edition.collectors['Legacy'] then
    return
end

---@type WoWEfficiency_Addon
local WoWEfficiency = LibStub('AceAddon-3.0'):GetAddon(addonName)
---@type WoWEfficiency_Debug
local Debug = WoWEfficiency:GetModule('Debug')
---@type WoWEfficiency_DB
local db = WoWEfficiency:GetModule('DB')
local LegacyData = addonNamespace.LegacyData

---@class WoWEfficiency_LegacyCriterion
---@field criteriaID? number
---@field completed? true Present only for completed criteria.
---@field quantity? number Present only when nonzero.
---@field requiredQuantity number
---@field flags number

---@class WoWEfficiency_LegacyChallenges
---@field catalogueBuild string Defaults apply only to achievements in this catalogue build.
---@field completedAchievements number[] Account-visible achievement completions.
---@field earnedByCharacter number[] Achievements credited to this character.
---@field criteria table<number, table<number, WoWEfficiency_LegacyCriterion>> Nonzero or completed criteria, indexed by achievement ID and API position.
---@field unavailableAchievementIDs number[] Catalogue achievements that could not be read during this capture.

---@class WoWEfficiency_LegacyTreeCurrency
---@field traitCurrencyID number
---@field quantity number
---@field maxQuantity? number
---@field spent number
---@field spentInTree? number

---@class WoWEfficiency_LegacyTree
---@field configID number
---@field nodes table<number, {ranksPurchased: number}> Only nodes with purchased ranks.
---@field currencies table<number, WoWEfficiency_LegacyTreeCurrency>

---@class WoWEfficiency_LegacySnapshot
---@field challenges? WoWEfficiency_LegacyChallenges
---@field perks? {trees: table<number, WoWEfficiency_LegacyTree>}
---@field updatedAt table<string, number>
---@field capturedAt number

---@class WoWEfficiency_Legacy: AceModule, AceEvent-3.0, AceBucket-3.0
---@field UpdateLegacy fun(self: WoWEfficiency_Legacy)
---@field UpdateChallenges fun(self: WoWEfficiency_Legacy)
---@field UpdatePerks fun(self: WoWEfficiency_Legacy)
---@field UpdateAccountProgress fun(self: WoWEfficiency_Legacy)
---@field OnTraitConfigUpdated fun(self: WoWEfficiency_Legacy, configIDs: table<number, number>)
---@field OnTreeCurrencyUpdated fun(self: WoWEfficiency_Legacy, treeIDs: table<number, number>)
---@field OnMajorFactionUpdated fun(self: WoWEfficiency_Legacy, event: string, factionID: number)
local Module = WoWEfficiency:NewModule('Legacy', 'AceEvent-3.0', 'AceBucket-3.0')

local GetAchievementInfo = GetAchievementInfo
local GetAchievementNumCriteria = GetAchievementNumCriteria
local GetAchievementCriteriaInfo = GetAchievementCriteriaInfo
local GetServerTime = GetServerTime
local C_Traits_GetConfigIDByTreeID = C_Traits.GetConfigIDByTreeID
local C_Traits_ConfigHasStagedChanges = C_Traits.ConfigHasStagedChanges
local C_Traits_GetTreeNodes = C_Traits.GetTreeNodes
local C_Traits_GetNodeInfo = C_Traits.GetNodeInfo
local C_Traits_GetTreeCurrencyInfo = C_Traits.GetTreeCurrencyInfo
local C_MajorFactions_GetMajorFactionData = C_MajorFactions.GetMajorFactionData
local C_MajorFactions_GetCurrentRenownLevel = C_MajorFactions.GetCurrentRenownLevel
local math_max = math.max

---Record section freshness without changing other Legacy sections.
---@param section string
---@param value table
local function SetLegacySection(section, value)
    local legacy = db:GetCharDBKey('legacy') or {}
    local now = GetServerTime()
    legacy[section] = value
    legacy.updatedAt = legacy.updatedAt or {}
    legacy.updatedAt[section] = now
    legacy.capturedAt = math_max(legacy.capturedAt or 0, now)
    db:UpdateCharDBKey('legacy', legacy)
end

---Read sparse character criteria; nil completion means the achievement is unavailable.
---@param achievementID number
---@return boolean|nil completed
---@return boolean|nil wasEarnedByMe
---@return table<number, WoWEfficiency_LegacyCriterion>|nil criteria
local function ReadChallenge(achievementID)
    local id, _, _, completed, _, _, _, _, _, _, _, _, wasEarnedByMe = GetAchievementInfo(achievementID)
    if not id or completed == nil or wasEarnedByMe == nil then return end

    local numCriteria = GetAchievementNumCriteria(achievementID)
    if numCriteria == nil then return end

    local criteria = {}
    for index = 1, numCriteria do
        local _, _, criteriaCompleted, quantity, requiredQuantity, _, flags, _, _, criteriaID =
            GetAchievementCriteriaInfo(achievementID, index)
        if criteriaCompleted == nil or quantity == nil or requiredQuantity == nil or flags == nil then return end

        if criteriaCompleted or quantity ~= 0 then
            criteria[index] = {
                criteriaID = criteriaID,
                completed = criteriaCompleted or nil,
                quantity = quantity ~= 0 and quantity or nil,
                requiredQuantity = requiredQuantity,
                flags = flags,
            }
        end
    end

    return completed, wasEarnedByMe, criteria
end

function Module:OnEnable()
    Debug:DebugPrint('Legacy Module Enabled.')

    self:RegisterEvent('PLAYER_ENTERING_WORLD', 'UpdateLegacy')
    self:RegisterBucketEvent(
        ---@diagnostic disable-next-line: param-type-mismatch
        { 'ACHIEVEMENT_EARNED', 'CRITERIA_UPDATE' },
        3,
        'UpdateLegacy'
    )
    self:RegisterBucketEvent('TRAIT_CONFIG_UPDATED', 3, 'OnTraitConfigUpdated')
    self:RegisterBucketEvent('TRAIT_TREE_CURRENCY_INFO_UPDATED', 3, 'OnTreeCurrencyUpdated')
    self:RegisterEvent('MAJOR_FACTION_RENOWN_LEVEL_CHANGED', 'OnMajorFactionUpdated')
    self:RegisterEvent('MAJOR_FACTION_UNLOCKED', 'OnMajorFactionUpdated')
end

---Refresh independent sections even when another section is unavailable.
function Module:UpdateLegacy()
    self:UpdateChallenges()
    self:UpdatePerks()
    self:UpdateAccountProgress()
end

function Module:UpdateChallenges()
    if not db:IsCharDBReady() then return end

    local challenges = {
        catalogueBuild = LegacyData.catalogueBuild,
        completedAchievements = {},
        earnedByCharacter = {},
        criteria = {},
        unavailableAchievementIDs = {},
    }
    local captured = false
    for _, achievementID in ipairs(LegacyData.achievementIDs) do
        local completed, wasEarnedByMe, criteria = ReadChallenge(achievementID)
        if completed ~= nil then
            if completed then
                challenges.completedAchievements[#challenges.completedAchievements + 1] = achievementID
            end
            if wasEarnedByMe then
                challenges.earnedByCharacter[#challenges.earnedByCharacter + 1] = achievementID
            end
            if next(criteria) then
                challenges.criteria[achievementID] = criteria
            end
            captured = true
        else
            -- Some catalogue achievements have no definition in the current client build.
            challenges.unavailableAchievementIDs[#challenges.unavailableAchievementIDs + 1] = achievementID
        end
    end

    if captured then
        SetLegacySection('challenges', challenges)
    end
end

---Save purchased ranks only when every Legacy config has no pending edits.
function Module:UpdatePerks()
    if not db:IsCharDBReady() then return end

    local trees = {}
    for _, treeID in ipairs(LegacyData.treeIDs) do
        local configID = C_Traits_GetConfigIDByTreeID(treeID)
        if not configID or C_Traits_ConfigHasStagedChanges(configID) then return end

        local nodeIDs = C_Traits_GetTreeNodes(treeID)
        local treeCurrencies = C_Traits_GetTreeCurrencyInfo(configID, treeID, true)
        if not nodeIDs or not treeCurrencies or #treeCurrencies == 0 then return end

        local nodes = {}
        for _, nodeID in ipairs(nodeIDs) do
            local nodeInfo = C_Traits_GetNodeInfo(configID, nodeID)
            if not nodeInfo or nodeInfo.ranksPurchased == nil then return end
            if nodeInfo.ranksPurchased > 0 then
                nodes[nodeID] = { ranksPurchased = nodeInfo.ranksPurchased }
            end
        end

        local currencies = {}
        for _, currency in ipairs(treeCurrencies) do
            currencies[currency.traitCurrencyID] = {
                traitCurrencyID = currency.traitCurrencyID,
                quantity = currency.quantity,
                maxQuantity = currency.maxQuantity,
                spent = currency.spent,
                spentInTree = currency.spentInTree,
            }
        end

        trees[treeID] = { configID = configID, nodes = nodes, currencies = currencies }
    end

    SetLegacySection('perks', { trees = trees })
end

---Legacy displays earned points through the reward faction's current renown level.
function Module:UpdateAccountProgress()
    if not db:IsCharDBReady() then return end

    local faction = C_MajorFactions_GetMajorFactionData(LegacyData.rewardFactionID)
    if not faction then return end

    local earnedPoints = C_MajorFactions_GetCurrentRenownLevel(LegacyData.rewardFactionID)
    if earnedPoints == nil then return end

    db:GetDB().global.legacy = {
        currencyID = LegacyData.currencyID,
        rewardFactionID = LegacyData.rewardFactionID,
        earnedPoints = earnedPoints,
        isUnlocked = faction.isUnlocked,
        maxLevel = faction.maxLevel,
        renownReputationEarned = faction.renownReputationEarned,
        renownLevelThreshold = faction.renownLevelThreshold,
    }
    db:TrackGlobalLastUpdated('legacy')
end

---@param configIDs table<number, number> Config IDs accumulated by AceBucket.
function Module:OnTraitConfigUpdated(configIDs)
    for _, treeID in ipairs(LegacyData.treeIDs) do
        local configID = C_Traits_GetConfigIDByTreeID(treeID)
        if configID and configIDs[configID] then
            self:UpdatePerks()
            return
        end
    end
end

---@param treeIDs table<number, number> Tree IDs accumulated by AceBucket.
function Module:OnTreeCurrencyUpdated(treeIDs)
    for _, treeID in ipairs(LegacyData.treeIDs) do
        if treeIDs[treeID] then
            self:UpdatePerks()
            self:UpdateAccountProgress()
            return
        end
    end
end

---@param event string
---@param factionID number
function Module:OnMajorFactionUpdated(event, factionID)
    if factionID ~= LegacyData.rewardFactionID then return end
    self:UpdateAccountProgress()
end
