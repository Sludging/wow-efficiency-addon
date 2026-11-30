-- Get the addon name passed by WoW when loading the file
local addonName, addonNamespace = ...

if not addonNamespace.Edition.collectors['Professions.Equipment'] then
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
local professionConfig = addonNamespace.Edition.professions

-- Define the Retail profession equipment collector module.
---@class WoWEfficiency_Professions_Equipment: AceModule, AceEvent-3.0, AceBucket-3.0
---@field UpdateEquipment fun(self: WoWEfficiency_Professions_Equipment)
local Module = WoWEfficiency:NewModule('Professions.Equipment', 'AceEvent-3.0', 'AceBucket-3.0')

-- Upvalue Retail-only APIs after the edition guard.
local _GetProfessions = GetProfessions
local _GetProfessionInfo = GetProfessionInfo
local _GetInventoryItemID = GetInventoryItemID
local _GetInventoryItemLink = GetInventoryItemLink
local _GetInventoryItemQuality = GetInventoryItemQuality
local _GetServerTime = GetServerTime
local _UnitLevel = UnitLevel
local C_Timer_After = C_Timer and C_Timer.After
local C_Item_GetDetailedItemLevelInfo = C_Item and C_Item.GetDetailedItemLevelInfo
local C_Item_GetItemInfo = C_Item and C_Item.GetItemInfo
local C_TradeSkillUI_GetProfessionInfoBySkillLineID = C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID
local C_TradeSkillUI_GetProfessionSlots = C_TradeSkillUI and C_TradeSkillUI.GetProfessionSlots
local C_TradeSkillUI_GetItemCraftedQualityByItemInfo = C_TradeSkillUI and C_TradeSkillUI.GetItemCraftedQualityByItemInfo
local C_TooltipInfo_GetInventoryItem = C_TooltipInfo and C_TooltipInfo.GetInventoryItem
local ENCHANT_LINE_TYPE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemEnchantmentPermanent

local STAT_KEYS = {
    'skill',
    'multicraft',
    'resourcefulness',
    'ingenuity',
    'craftingSpeed',
    'deftness',
    'finesse',
    'perception',
}

local STAT_PATTERNS = {
    { key = 'multicraft', pattern = '%+(%d+)%s+multicraft' },
    { key = 'resourcefulness', pattern = '%+(%d+)%s+resourcefulness' },
    { key = 'ingenuity', pattern = '%+(%d+)%s+ingenuity' },
    { key = 'craftingSpeed', pattern = '%+(%d+)%s+crafting%s+speed' },
    { key = 'deftness', pattern = '%+(%d+)%s+deftness' },
    { key = 'finesse', pattern = '%+(%d+)%s+finesse' },
    { key = 'perception', pattern = '%+(%d+)%s+perception' },
}

local function CreateEmptyStats()
    return {
        skill = 0,
        multicraft = 0,
        resourcefulness = 0,
        ingenuity = 0,
        craftingSpeed = 0,
        deftness = 0,
        finesse = 0,
        perception = 0,
    }
end

local function AddStats(target, source)
    if not source then
        return
    end
    for _, key in ipairs(STAT_KEYS) do
        local amount = source[key]
        if type(amount) == 'number' and amount > 0 then
            target[key] = (target[key] or 0) + amount
        end
    end
end

-- Remove WoW color, atlas, and texture escape sequences so tooltip matching is stable.
local function CleanTooltipText(text)
    if type(text) ~= 'string' then
        return ''
    end
    local cleaned = text
    cleaned = cleaned:gsub('|c%x%x%x%x%x%x%x%x', '')
    cleaned = cleaned:gsub('|r', '')
    cleaned = cleaned:gsub('|A:[^|]+|a', '')
    cleaned = cleaned:gsub('|T[^|]+|t', '')
    cleaned = cleaned:gsub('^%s+', ''):gsub('%s+$', '')
    return cleaned
end

local function ParseEnchantIDFromLink(itemLink)
    if type(itemLink) ~= 'string' then
        return 0
    end
    local enchantStr = itemLink:match('item:%d+:(%d*)')
    return tonumber(enchantStr) or 0
end

local function ParseItemNameFromLink(itemLink)
    if type(itemLink) ~= 'string' then
        return nil
    end
    return itemLink:match('%[(.-)%]')
end

local function ParseStatsFromLine(cleanedText, targetStats)
    local lower = cleanedText:lower()

    -- Match both "Increases Midnight Alchemy skill by 18" and "+18 Alchemy Skill".
    local skillBonus = lower:match('increases%s+.-%s+skill%s+by%s+(%d+)')
        or lower:match('%+(%d+)%s+[%a%s%-]-skill%f[%A]')
    if skillBonus then
        local amount = tonumber(skillBonus)
        if amount and amount > 0 then
            targetStats.skill = targetStats.skill + amount
        end
    end

    for _, entry in ipairs(STAT_PATTERNS) do
        local matched = lower:match(entry.pattern)
        if matched then
            local amount = tonumber(matched)
            if amount and amount > 0 then
                targetStats[entry.key] = targetStats[entry.key] + amount
            end
        end
    end
end

local function ParseTooltipEquipmentDetails(slotID)
    local itemStats = CreateEmptyStats()
    local enchantStats = CreateEmptyStats()
    local enchantText = nil

    if not C_TooltipInfo_GetInventoryItem then
        return itemStats, enchantStats, enchantText
    end

    local tooltipData = C_TooltipInfo_GetInventoryItem('player', slotID)
    if not tooltipData or type(tooltipData.lines) ~= 'table' then
        return itemStats, enchantStats, enchantText
    end

    for _, line in ipairs(tooltipData.lines) do
        local cleaned = CleanTooltipText(line.leftText)
        if cleaned ~= '' then
            local isEnchantLine = (ENCHANT_LINE_TYPE ~= nil and line.type == ENCHANT_LINE_TYPE)
                or cleaned:match('^Enchanted:') ~= nil

            if isEnchantLine then
                local stripped = cleaned:gsub('^Enchanted:%s*', '')
                if stripped ~= '' then
                    enchantText = stripped
                end
                ParseStatsFromLine(cleaned, enchantStats)
            else
                ParseStatsFromLine(cleaned, itemStats)
            end
        end
    end

    return itemStats, enchantStats, enchantText
end

-- Discover the player's learned professions that have Retail equipment slots (Primary 1 & 2, Fishing, Cooking).
local function GetEquipableProfessions()
    local prof1, prof2, _, fishing, cooking = _GetProfessions()
    local indices = { prof1, prof2, fishing, cooking }
    local professions = {}

    for _, professionIndex in ipairs(indices) do
        if professionIndex then
            local name, _, _, _, _, _, skillLineID = _GetProfessionInfo(professionIndex)
            if skillLineID and skillLineID > 0 then
                professions[#professions + 1] = {
                    id = skillLineID,
                    name = name,
                }
            end
        end
    end

    return professions
end

function Module:OnInitialize()
    self.pendingRefresh = false
    Debug:DebugPrint('Professions.Equipment Module Initialized.')
end

function Module:OnEnable()
    Debug:DebugPrint('Professions.Equipment Module Enabled.')

    self:RegisterEvent('PLAYER_ENTERING_WORLD', 'UpdateEquipment')
    self:RegisterEvent('UNIT_INVENTORY_CHANGED', 'OnUnitInventoryChanged')
    self:RegisterBucketEvent(
        {
            'PLAYER_EQUIPMENT_CHANGED',
            'SKILL_LINES_CHANGED',
        },
        3,
        'UpdateEquipment'
    )
end

function Module:OnUnitInventoryChanged(_, unit)
    if unit ~= 'player' then
        return
    end
    self:ScheduleDeferredRefresh()
end

function Module:ScheduleDeferredRefresh()
    if self.pendingRefresh or not C_Timer_After then
        return
    end
    self.pendingRefresh = true
    C_Timer_After(1, function()
        self.pendingRefresh = false
        self:UpdateEquipment()
    end)
end

function Module:BuildSlotSnapshot(slotID, slotIndex)
    local slotType = slotIndex == 1 and 'tool' or 'accessory'
    local itemID = _GetInventoryItemID('player', slotID)
    if not itemID then
        return {
            slotID = slotID,
            slotIndex = slotIndex,
            slotType = slotType,
            equipped = false,
        }, false
    end

    local itemLink = _GetInventoryItemLink('player', slotID)
    local cachedItemName = itemLink and C_Item_GetItemInfo and C_Item_GetItemInfo(itemLink)
    local itemLevel = itemLink and C_Item_GetDetailedItemLevelInfo and C_Item_GetDetailedItemLevelInfo(itemLink) or nil

    if not itemLink or not cachedItemName or not itemLevel then
        -- Item exists in the slot but its client data is not cached yet; retry once loaded.
        if Item and Item.CreateFromEquipmentSlot then
            local itemObj = Item:CreateFromEquipmentSlot(slotID)
            if itemObj and not itemObj:IsItemEmpty() then
                itemObj:ContinueOnItemLoad(function()
                    self:ScheduleDeferredRefresh()
                end)
            end
        end
        return nil, true
    end

    local itemName = cachedItemName or ParseItemNameFromLink(itemLink) or ''
    local rarity = _GetInventoryItemQuality('player', slotID)
    local craftedQuality = C_TradeSkillUI_GetItemCraftedQualityByItemInfo
        and C_TradeSkillUI_GetItemCraftedQualityByItemInfo(itemLink)
        or nil
    local enchantID = ParseEnchantIDFromLink(itemLink)
    local itemStats, enchantStats, enchantText = ParseTooltipEquipmentDetails(slotID)

    return {
        slotID = slotID,
        slotIndex = slotIndex,
        slotType = slotType,
        equipped = true,
        itemID = itemID,
        itemLink = itemLink,
        itemName = itemName,
        itemLevel = itemLevel,
        rarity = rarity,
        craftedQuality = craftedQuality,
        enchantID = enchantID,
        enchantText = enchantText,
        stats = itemStats,
        enchantStats = enchantStats,
    }, false
end

function Module:UpdateEquipment()
    if not db:IsCharDBReady() then
        return
    end

    local playerLevel = _UnitLevel('player')
    if playerLevel < professionConfig.minLevel then
        return
    end

    if not C_TradeSkillUI_GetProfessionInfoBySkillLineID or not C_TradeSkillUI_GetProfessionSlots then
        return
    end

    local previousEquipment = db:GetCharDBKey('professionEquipment') or {}
    local equipmentDB = {}
    local now = _GetServerTime()

    for _, profession in ipairs(GetEquipableProfessions()) do
        local skillLineID = profession.id
        local profInfo = C_TradeSkillUI_GetProfessionInfoBySkillLineID(skillLineID)
        local slotIDs = profInfo and profInfo.profession and C_TradeSkillUI_GetProfessionSlots(profInfo.profession)

        if type(slotIDs) == 'table' and #slotIDs > 0 then
            local slots = {}
            local totals = CreateEmptyStats()
            local hasUncachedSlot = false

            for slotIndex, slotID in ipairs(slotIDs) do
                local snapshot, needsRetry = self:BuildSlotSnapshot(slotID, slotIndex)
                if needsRetry then
                    hasUncachedSlot = true
                    break
                end
                slots[slotIndex] = snapshot
                if snapshot and snapshot.equipped then
                    AddStats(totals, snapshot.stats)
                    AddStats(totals, snapshot.enchantStats)
                end
            end

            if hasUncachedSlot then
                -- Keep previously captured data for this profession until the item cache finishes loading.
                if previousEquipment[skillLineID] then
                    equipmentDB[skillLineID] = previousEquipment[skillLineID]
                end
            else
                equipmentDB[skillLineID] = {
                    skillLineID = skillLineID,
                    professionName = profession.name,
                    slots = slots,
                    totals = totals,
                    updatedAt = now,
                }
            end
        elseif previousEquipment[skillLineID] then
            equipmentDB[skillLineID] = previousEquipment[skillLineID]
        end
    end

    db:UpdateCharDBKey('professionEquipment', equipmentDB)
    Debug:DebugPrint('Profession equipment updated')
end
