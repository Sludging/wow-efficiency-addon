-- Get the addon namespace
local _, addonNamespace = ...

-- DB2-verified permanent profession tool enchant stats, keyed by canonical expansion
-- then SpellItemEnchantment.ID.
--
-- How to refresh for new patches/expansions:
--   1. Download SpellItemEnchantment CSV from https://wago.tools/db2/SpellItemEnchantment/csv
--      (verified against build 12.1.5.70783 and live 12.1.7).
--   2. Filter permanent stat enchants: Duration == 0 and Effect_0 == 5 (ITEM_ENCHANTMENT_TYPE_STAT).
--   3. Match profession stat ItemMod IDs in EffectArg_0:
--        76 = resourcefulness, 77 = finesse, 78 = deftness,
--        79 = perception, 80 = craftingSpeed, 81 = multicraft, 82 = ingenuity
--   4. Compute the integer stat bonus: math.floor(math.abs((EffectScalingPoints_0 / ScalingClass) * 10)).
--      (Temporary stones like Razor Sharp have Duration == 7200 and are excluded.)
--
-- Midnight tool enchant tooltips omit numeric stat values (e.g. "Enchant Tool - Haranir Multicrafting"),
-- so resolving by numeric enchantID from the itemLink is authoritative across all client locales.
addonNamespace.ToolEnchants = {
    Dragonflight = {
        -- Draconic Deftness (ranks 1-3)
        [6656] = { stat = 'deftness', value = 22 },
        [6657] = { stat = 'deftness', value = 30 },
        [6658] = { stat = 'deftness', value = 38 },
        -- Draconic Finesse (ranks 1-3)
        [6659] = { stat = 'finesse', value = 22 },
        [6660] = { stat = 'finesse', value = 30 },
        [6661] = { stat = 'finesse', value = 38 },
        -- Draconic Ingenuity (ranks 1-3)
        [6662] = { stat = 'ingenuity', value = 22 },
        [6663] = { stat = 'ingenuity', value = 30 },
        [6664] = { stat = 'ingenuity', value = 38 },
        -- Draconic Perception (ranks 1-3)
        [6665] = { stat = 'perception', value = 22 },
        [6666] = { stat = 'perception', value = 30 },
        [6667] = { stat = 'perception', value = 38 },
        -- Draconic Resourcefulness (ranks 1-3)
        [6668] = { stat = 'resourcefulness', value = 22 },
        [6669] = { stat = 'resourcefulness', value = 30 },
        [6670] = { stat = 'resourcefulness', value = 38 },
    },
    TWW = {
        -- Algari Deftness (ranks 1-3)
        [7365] = { stat = 'deftness', value = 69 },
        [7366] = { stat = 'deftness', value = 92 },
        [7367] = { stat = 'deftness', value = 115 },
        -- Algari Finesse (ranks 1-3)
        [7368] = { stat = 'finesse', value = 69 },
        [7369] = { stat = 'finesse', value = 92 },
        [7370] = { stat = 'finesse', value = 115 },
        -- Algari Ingenuity (ranks 1-3)
        [7371] = { stat = 'ingenuity', value = 69 },
        [7372] = { stat = 'ingenuity', value = 92 },
        [7373] = { stat = 'ingenuity', value = 115 },
        -- Algari Perception (ranks 1-3)
        [7374] = { stat = 'perception', value = 69 },
        [7375] = { stat = 'perception', value = 92 },
        [7376] = { stat = 'perception', value = 115 },
        -- Algari Resourcefulness (ranks 1-3)
        [7377] = { stat = 'resourcefulness', value = 69 },
        [7378] = { stat = 'resourcefulness', value = 92 },
        [7379] = { stat = 'resourcefulness', value = 115 },
    },
    Midnight = {
        -- Amani Perception (ranks 1-2)
        [7974] = { stat = 'perception', value = 15 },
        [7975] = { stat = 'perception', value = 30 },
        -- Amani Resourcefulness (ranks 1-2)
        [7976] = { stat = 'resourcefulness', value = 15 },
        [7977] = { stat = 'resourcefulness', value = 30 },
        -- Haranir Finesse (ranks 1-2)
        [8002] = { stat = 'finesse', value = 15 },
        [8003] = { stat = 'finesse', value = 30 },
        -- Haranir Multicrafting (ranks 1-2)
        [8004] = { stat = 'multicraft', value = 15 },
        [8005] = { stat = 'multicraft', value = 30 },
        -- Sin'dorei Deftness (ranks 1-2)
        [8032] = { stat = 'deftness', value = 15 },
        [8033] = { stat = 'deftness', value = 30 },
        -- Ren'dorei Ingenuity (ranks 1-2)
        [8034] = { stat = 'ingenuity', value = 15 },
        [8035] = { stat = 'ingenuity', value = 30 },
    },
}
