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
local _GetInventoryItemTexture = GetInventoryItemTexture
local _GetServerTime = GetServerTime
local _UnitLevel = UnitLevel
local C_Timer_After = C_Timer and C_Timer.After
local C_Item_GetDetailedItemLevelInfo = C_Item and C_Item.GetDetailedItemLevelInfo
local C_Item_GetItemInfo = C_Item and C_Item.GetItemInfo
local C_Item_GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant
local C_Item_GetItemStats = C_Item and C_Item.GetItemStats
local C_Container_GetContainerNumSlots = C_Container and C_Container.GetContainerNumSlots
local C_Container_GetContainerItemInfo = C_Container and C_Container.GetContainerItemInfo
local C_TradeSkillUI_GetProfessionInfoBySkillLineID = C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID
local C_TradeSkillUI_GetProfessionSlots = C_TradeSkillUI and C_TradeSkillUI.GetProfessionSlots
local C_TradeSkillUI_GetItemCraftedQualityByItemInfo = C_TradeSkillUI and C_TradeSkillUI.GetItemCraftedQualityByItemInfo
local C_TooltipInfo_GetInventoryItem = C_TooltipInfo and C_TooltipInfo.GetInventoryItem
local C_TooltipInfo_GetBagItem = C_TooltipInfo and C_TooltipInfo.GetBagItem
local ENCHANT_LINE_TYPE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemEnchantmentPermanent
local ITEM_CLASS_PROFESSION = (Enum and Enum.ItemClass and Enum.ItemClass.Profession) or 19
local REAGENT_BAG_INDEX = (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5

-- Enum.ItemClass.Profession (19) subClassID -> base profession skillLineID.
local PROFESSION_SUBCLASS_TO_SKILLLINE = {
    [0] = 164,  -- Blacksmithing
    [1] = 165,  -- Leatherworking
    [2] = 171,  -- Alchemy
    [3] = 182,  -- Herbalism
    [4] = 185,  -- Cooking
    [5] = 186,  -- Mining
    [6] = 197,  -- Tailoring
    [7] = 202,  -- Engineering
    [8] = 333,  -- Enchanting
    [9] = 356,  -- Fishing
    [10] = 393, -- Skinning
    [11] = 755, -- Jewelcrafting
    [12] = 773, -- Inscription
}

-- Enum.ExpansionLevel -> canonical expansion key used by WowEfficiency.
local EXPAC_ID_TO_KEY = {
    [9] = 'Dragonflight',
    [10] = 'TWW',
    [11] = 'Midnight',
}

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

-- Flatten expansion-keyed DB2 tool enchant data into a single enchantID -> { stat, value } lookup.
local function BuildToolEnchantLookup(toolEnchantsByExpansion)
    local lookup = {}
    if type(toolEnchantsByExpansion) ~= 'table' then
        return lookup
    end
    for _, enchants in pairs(toolEnchantsByExpansion) do
        if type(enchants) == 'table' then
            for enchantID, bonus in pairs(enchants) do
                if type(enchantID) == 'number' and type(bonus) == 'table'
                    and type(bonus.stat) == 'string' and type(bonus.value) == 'number' and bonus.value > 0
                then
                    lookup[enchantID] = bonus
                end
            end
        end
    end
    return lookup
end

local TOOL_ENCHANT_BY_ID = BuildToolEnchantLookup(addonNamespace.ToolEnchants)

local function EscapeLuaPattern(text)
    return text:gsub('([%^%$%(%)%%%.%[%]%*%+%-%?])', '%%%1')
end

-- Locale-independent keys returned by C_Item.GetItemStats mapped to WowEfficiency stat fields.
local ITEM_STAT_KEY_MAP = {
    ITEM_MOD_MULTICRAFT_SHORT = 'multicraft',
    ITEM_MOD_RESOURCEFULNESS_SHORT = 'resourcefulness',
    ITEM_MOD_INGENUITY_SHORT = 'ingenuity',
    ITEM_MOD_CRAFTING_SPEED_SHORT = 'craftingSpeed',
    ITEM_MOD_DEFTNESS_SHORT = 'deftness',
    ITEM_MOD_FINESSE_SHORT = 'finesse',
    ITEM_MOD_PERCEPTION_SHORT = 'perception',
}

local function BuildLocalizedStatPatterns()
    local specs = {
        { key = 'multicraft', globalName = 'ITEM_MOD_MULTICRAFT_SHORT', fallback = 'Multicraft' },
        { key = 'resourcefulness', globalName = 'ITEM_MOD_RESOURCEFULNESS_SHORT', fallback = 'Resourcefulness' },
        { key = 'ingenuity', globalName = 'ITEM_MOD_INGENUITY_SHORT', fallback = 'Ingenuity' },
        { key = 'craftingSpeed', globalName = 'ITEM_MOD_CRAFTING_SPEED_SHORT', fallback = 'Crafting Speed' },
        { key = 'deftness', globalName = 'ITEM_MOD_DEFTNESS_SHORT', fallback = 'Deftness' },
        { key = 'finesse', globalName = 'ITEM_MOD_FINESSE_SHORT', fallback = 'Finesse' },
        { key = 'perception', globalName = 'ITEM_MOD_PERCEPTION_SHORT', fallback = 'Perception' },
    }
    local patterns = {}
    for _, spec in ipairs(specs) do
        local localized = _G[spec.globalName]
        local labels = {}
        if type(localized) == 'string' and localized ~= '' then
            labels[#labels + 1] = localized
        end
        if not localized or localized:lower() ~= spec.fallback:lower() then
            labels[#labels + 1] = spec.fallback
        end
        for _, label in ipairs(labels) do
            local escaped = EscapeLuaPattern(label:lower()):gsub('%s+', '%%s+')
            patterns[#patterns + 1] = {
                key = spec.key,
                pattern = '%+(%d+)%s+' .. escaped,
            }
            patterns[#patterns + 1] = {
                key = spec.key,
                pattern = escaped .. '%s*%+(%d+)',
            }
        end
    end
    return patterns
end

local STAT_PATTERNS = BuildLocalizedStatPatterns()

local LOCALIZED_ENCHANT_PREFIX = (function()
    local template = _G.ENCHANTED_TOOLTIP_LINE
    if type(template) == 'string' and template ~= '' then
        local prefix = template:gsub('%%s.*$', '')
        if prefix ~= '' then
            return prefix
        end
    end
    return 'Enchanted: '
end)()
local ENCHANT_PREFIX_PATTERN = '^' .. EscapeLuaPattern(LOCALIZED_ENCHANT_PREFIX:gsub('%s+$', '')) .. '%s*'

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

local function DetectExpansionFromTooltipLine(lower)
    if lower:find('midnight', 1, true) then
        return 'Midnight'
    end
    if lower:find('khaz algar', 1, true) then
        return 'TWW'
    end
    if lower:find('dragon isles', 1, true) then
        return 'Dragonflight'
    end
    return nil
end

local function ReadBaseItemStats(itemLink)
    local stats = CreateEmptyStats()
    if not itemLink or not C_Item_GetItemStats then
        return stats, false
    end
    local raw = C_Item_GetItemStats(itemLink)
    if type(raw) ~= 'table' then
        return stats, false
    end
    local foundAny = false
    for apiKey, targetKey in pairs(ITEM_STAT_KEY_MAP) do
        local value = raw[apiKey]
        if type(value) == 'number' and value > 0 then
            stats[targetKey] = value
            foundAny = true
        end
    end
    return stats, foundAny
end

local function MergeStatsFallback(primary, fallback)
    local merged = CreateEmptyStats()
    for _, key in ipairs(STAT_KEYS) do
        local value = primary[key]
        if type(value) ~= 'number' or value <= 0 then
            value = fallback[key]
        end
        if type(value) == 'number' and value > 0 then
            merged[key] = value
        end
    end
    return merged
end

-- Resolve permanent tool enchant stats from DB2-verified enchantID first (locale-independent
-- and accurate for Midnight enchants whose tooltips omit numeric values), falling back to
-- tooltip-scraped stats for unknown or non-catalogue enchants (e.g. fishing lures).
local function ResolveEnchantStats(enchantID, tooltipEnchantStats)
    if type(enchantID) == 'number' and enchantID > 0 then
        local known = TOOL_ENCHANT_BY_ID[enchantID]
        if known then
            local stats = CreateEmptyStats()
            if stats[known.stat] ~= nil then
                stats[known.stat] = known.value
                return stats
            end
        end
    end
    return tooltipEnchantStats or CreateEmptyStats()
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

    local matchedKeys = {}
    for _, entry in ipairs(STAT_PATTERNS) do
        if not matchedKeys[entry.key] then
            local matched = lower:match(entry.pattern)
            if matched then
                local amount = tonumber(matched)
                if amount and amount > 0 then
                    targetStats[entry.key] = targetStats[entry.key] + amount
                    matchedKeys[entry.key] = true
                end
            end
        end
    end
end

local function ParseTooltipLines(tooltipData)
    local itemStats = CreateEmptyStats()
    local enchantStats = CreateEmptyStats()
    local enchantText = nil
    local tooltipExpansion = nil

    if not tooltipData or type(tooltipData.lines) ~= 'table' then
        return itemStats, enchantStats, enchantText, tooltipExpansion
    end

    for _, line in ipairs(tooltipData.lines) do
        local cleaned = CleanTooltipText(line.leftText)
        if cleaned ~= '' then
            local isEnchantLine = (ENCHANT_LINE_TYPE ~= nil and line.type == ENCHANT_LINE_TYPE)
                or cleaned:match(ENCHANT_PREFIX_PATTERN) ~= nil
                or cleaned:match('^Enchanted:') ~= nil

            if isEnchantLine then
                local stripped = cleaned:gsub(ENCHANT_PREFIX_PATTERN, ''):gsub('^Enchanted:%s*', '')
                if stripped ~= '' then
                    enchantText = stripped
                end
                ParseStatsFromLine(cleaned, enchantStats)
            else
                if not tooltipExpansion then
                    local lower = cleaned:lower()
                    tooltipExpansion = DetectExpansionFromTooltipLine(lower)
                end
                ParseStatsFromLine(cleaned, itemStats)
            end
        end
    end

    return itemStats, enchantStats, enchantText, tooltipExpansion
end

local function ResolveExpansionKey(expacID, tooltipExpansion)
    -- Prefer Blizzard's locale-independent numeric expacID before tooltip text heuristics.
    if type(expacID) == 'number' and EXPAC_ID_TO_KEY[expacID] then
        return EXPAC_ID_TO_KEY[expacID]
    end
    if tooltipExpansion then
        return tooltipExpansion
    end
    return nil
end

-- Discover the player's learned professions that have Retail equipment slots (Primary 1 & 2, Fishing, Cooking).
local function GetEquipableProfessions()
    local prof1, prof2, _, fishing, cooking = _GetProfessions()
    local indices = { [1] = prof1, [2] = prof2, [3] = fishing, [4] = cooking }
    local professions = {}

    for i = 1, 4 do
        local professionIndex = indices[i]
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
            'BAG_UPDATE_DELAYED',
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
    local cachedItemName, infoRarity, infoIconFileID, expacID
    if itemLink and C_Item_GetItemInfo then
        local _
        cachedItemName, _, infoRarity, _, _, _, _, _, _, infoIconFileID, _, _, _, _, expacID =
            C_Item_GetItemInfo(itemLink)
    end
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
    local rarity = _GetInventoryItemQuality('player', slotID) or infoRarity
    local iconFileID = (_GetInventoryItemTexture and _GetInventoryItemTexture('player', slotID)) or infoIconFileID
    local craftedQuality = C_TradeSkillUI_GetItemCraftedQualityByItemInfo
        and C_TradeSkillUI_GetItemCraftedQualityByItemInfo(itemLink)
        or nil
    local enchantID = ParseEnchantIDFromLink(itemLink)
    local tooltipData = C_TooltipInfo_GetInventoryItem and C_TooltipInfo_GetInventoryItem('player', slotID) or nil
    local tooltipStats, tooltipEnchantStats, enchantText, tooltipExpansion = ParseTooltipLines(tooltipData)
    local enchantStats = ResolveEnchantStats(enchantID, tooltipEnchantStats)
    local apiBaseStats = ReadBaseItemStats(itemLink)
    local itemStats = MergeStatsFallback(apiBaseStats, tooltipStats)
    local expansion = ResolveExpansionKey(expacID, tooltipExpansion)

    return {
        slotID = slotID,
        slotIndex = slotIndex,
        slotType = slotType,
        equipped = true,
        itemID = itemID,
        itemLink = itemLink,
        itemName = itemName,
        iconFileID = iconFileID,
        itemLevel = itemLevel,
        rarity = rarity,
        craftedQuality = craftedQuality,
        expacID = expacID,
        expansion = expansion,
        enchantID = enchantID,
        enchantText = enchantText,
        stats = itemStats,
        enchantStats = enchantStats,
    }, false
end

-- Scan player bags for alternate profession tools so multi-tool crafters (MC/RF/Ing) are tracked per expansion.
function Module:ScanBagProfessionTools(learnedSkillLines)
    local bagToolsBySkillLine = {}
    local hasUncachedTool = false

    if not C_Container_GetContainerNumSlots or not C_Container_GetContainerItemInfo or not C_Item_GetItemInfoInstant then
        return bagToolsBySkillLine, false
    end

    local maxBag = math.max(NUM_BAG_SLOTS or 4, REAGENT_BAG_INDEX)

    for bagID = 0, maxBag do
        local numSlots = C_Container_GetContainerNumSlots(bagID) or 0
        for bagSlot = 1, numSlots do
            local containerInfo = C_Container_GetContainerItemInfo(bagID, bagSlot)
            local itemLink = containerInfo and containerInfo.hyperlink
            if itemLink then
                local _, _, _, equipLoc, instantIcon, classID, subClassID = C_Item_GetItemInfoInstant(itemLink)
                if equipLoc == 'INVTYPE_PROFESSION_TOOL' and classID == ITEM_CLASS_PROFESSION then
                    local skillLineID = PROFESSION_SUBCLASS_TO_SKILLLINE[subClassID]
                    if skillLineID and learnedSkillLines[skillLineID] then
                        local cachedItemName, infoRarity, infoIconFileID, expacID
                        if C_Item_GetItemInfo then
                            local _
                            cachedItemName, _, infoRarity, _, _, _, _, _, _, infoIconFileID, _, _, _, _, expacID =
                                C_Item_GetItemInfo(itemLink)
                        end
                        local itemLevel = C_Item_GetDetailedItemLevelInfo and C_Item_GetDetailedItemLevelInfo(itemLink) or nil

                        if not cachedItemName or not itemLevel then
                            hasUncachedTool = true
                            if Item and Item.CreateFromBagAndSlot then
                                local itemObj = Item:CreateFromBagAndSlot(bagID, bagSlot)
                                if itemObj and not itemObj:IsItemEmpty() then
                                    itemObj:ContinueOnItemLoad(function()
                                        self:ScheduleDeferredRefresh()
                                    end)
                                end
                            end
                        else
                            local enchantID = ParseEnchantIDFromLink(itemLink)
                            local tooltipData = C_TooltipInfo_GetBagItem and C_TooltipInfo_GetBagItem(bagID, bagSlot) or nil
                            local tooltipStats, tooltipEnchantStats, enchantText, tooltipExpansion = ParseTooltipLines(tooltipData)
                            local enchantStats = ResolveEnchantStats(enchantID, tooltipEnchantStats)
                            local apiBaseStats = ReadBaseItemStats(itemLink)
                            local itemStats = MergeStatsFallback(apiBaseStats, tooltipStats)
                            local expansion = ResolveExpansionKey(expacID, tooltipExpansion)
                            local craftedQuality = C_TradeSkillUI_GetItemCraftedQualityByItemInfo
                                and C_TradeSkillUI_GetItemCraftedQualityByItemInfo(itemLink)
                                or nil
                            local list = bagToolsBySkillLine[skillLineID]
                            if not list then
                                list = {}
                                bagToolsBySkillLine[skillLineID] = list
                            end

                            list[#list + 1] = {
                                itemID = containerInfo.itemID,
                                itemLink = itemLink,
                                itemName = cachedItemName or ParseItemNameFromLink(itemLink) or '',
                                iconFileID = containerInfo.iconFileID or infoIconFileID or instantIcon,
                                itemLevel = itemLevel,
                                rarity = containerInfo.quality or infoRarity,
                                craftedQuality = craftedQuality,
                                expacID = expacID,
                                expansion = expansion,
                                enchantID = enchantID,
                                enchantText = enchantText,
                                stats = itemStats,
                                enchantStats = enchantStats,
                            }
                        end
                    end
                end
            end
        end
    end

    return bagToolsBySkillLine, hasUncachedTool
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
    local professions = GetEquipableProfessions()
    local learnedSkillLines = {}
    for _, profession in ipairs(professions) do
        learnedSkillLines[profession.id] = true
    end

    local bagToolsBySkillLine, hasUncachedBagTool = self:ScanBagProfessionTools(learnedSkillLines)

    for _, profession in ipairs(professions) do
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
                local bagTools = hasUncachedBagTool
                    and (previousEquipment[skillLineID] and previousEquipment[skillLineID].bagTools or {})
                    or (bagToolsBySkillLine[skillLineID] or {})
                equipmentDB[skillLineID] = {
                    skillLineID = skillLineID,
                    professionName = profession.name,
                    slots = slots,
                    bagTools = bagTools,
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
