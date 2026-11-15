--[[
Loadouts are Blizzard Equipment Manager sets. A set whose name ends in
"-@<loadout>" is the loadout <loadout>: the set "Arms -@2h" is the loadout
"2h". Sets without that suffix are ignored. This module only reads sets.
--]]

local logger = Loadouts.Logger:new()
Loadouts.logger = logger
Loadouts.Tokens = {
    slot = logger:token("slot", Loadouts.lightBlue),
    loadout = logger:token("loadout", Loadouts.teal),
    macro = logger:token("macro", Loadouts.blue),
    code = logger:token("code", Loadouts.teal),
    cmd = logger:token("cmd", Loadouts.teal),
    args = logger:token("args", Loadouts.lightBlue),
}

function Loadouts.log(level)
    return logger:log(level)
end

Loadouts.EquipmentSets = {}
local ES = Loadouts.EquipmentSets
local log = Loadouts.log
local t = Loadouts.Tokens
local Shared = Loadouts.Shared

local MAX_EQUIPPED_SLOT = 19

-- Only slots that can be swapped in combat are written to macros. The
-- client's own list (main hand, off hand, ranged on Forever) is used when
-- present.
local weaponSlots = INVSLOTS_EQUIPABLE_IN_COMBAT or {
    [Shared.SlotLocs.MAINHANDSLOT] = true,
    [Shared.SlotLocs.SECONDARYHANDSLOT] = true,
    [Shared.SlotLocs.RANGEDSLOT] = true,
}

-- "Arms -@2h" -> "2h"; "Arms" -> nil
function ES.parseLoadoutName(setName)
    if type(setName) ~= "string" then return nil end
    local loadoutName = setName:match("%-@%s*(.-)%s*$")
    if loadoutName and loadoutName ~= "" then
        return loadoutName
    end
    return nil
end

-- Warnings are printed once, and again only when their text changes.
local reported = {}
local function warnOnce(key, text, build)
    if reported[key] == text then return end
    reported[key] = text
    if text then build(log("error")):flush() end
end

-- setID -> {[slot] = itemID} for the non-ignored, non-empty weapon slots.
local function getSetItems(setID, setName)
    local items = {}
    local nonWeapons = {}
    local itemIDs = C_EquipmentSet.GetItemIDs(setID) or {}
    local ignored = C_EquipmentSet.GetIgnoredSlots(setID) or {}
    for slot = 1, MAX_EQUIPPED_SLOT do
        local itemID = itemIDs[slot]
        if itemID and itemID > 0 and not ignored[slot] then
            if weaponSlots[slot] then
                items[slot] = itemID
            else
                local slotName = Shared.SlotLocNames[slot]
                table.insert(nonWeapons, Shared.HumanSlotNames[slotName] or tostring(slot))
            end
        end
    end

    local offending = table.concat(nonWeapons, ", ")
    warnOnce("nonweapon:" .. setID, offending ~= "" and offending or nil, function(l)
        return l:print("Equipment set ")
            :print(setName):as(t.loadout)
            :print(" has non-weapon slots that are not ignored: ")
            :print(offending):as(t.slot)
            :print(". Only weapons are written to macros. Select the set in the Equipment Manager and press Save to ignore them.")
    end)
    return items
end

-- void -> {[loadoutName] = {setID = n, setName = s, items = {[slot] = itemID}}}
function ES.getLoadouts()
    local loadouts = {}
    local setIDs = C_EquipmentSet.GetEquipmentSetIDs() or {}
    table.sort(setIDs)
    for _, setID in ipairs(setIDs) do
        local setName = C_EquipmentSet.GetEquipmentSetInfo(setID)
        local loadoutName = ES.activeLoadoutName(setName)
        if loadoutName then
            local existing = loadouts[loadoutName]
            if existing then
                warnOnce("dup:" .. loadoutName, existing.setName .. "|" .. setName, function(l)
                    return l:print("Equipment sets ")
                        :print(existing.setName):as(t.loadout)
                        :print(" and ")
                        :print(setName):as(t.loadout)
                        :print(" both define loadout ")
                        :print(loadoutName):as(t.loadout)
                        :print("; using the first.")
                end)
            else
                loadouts[loadoutName] = {
                    setID = setID,
                    setName = setName,
                    items = getSetItems(setID, setName),
                }
            end
        end
    end
    return loadouts
end

-- string -> true | (false, reason)
function ES.equip(loadoutName)
    local loadout = ES.getLoadouts()[loadoutName]
    if not loadout then
        return false, "not recognized"
    end
    if InCombatLockdown() then
        return false, "cannot be equipped in combat; use a macro"
    end
    C_EquipmentSet.UseEquipmentSet(loadout.setID)
    return true
end

function ES.isWeaponSlot(slot)
    return weaponSlots[slot] == true
end

local function maxNameLength()
    local popup = GearManagerPopupFrame
    local box = popup and popup.BorderBox and popup.BorderBox.IconSelectorEditBox
    local max = box and box.GetMaxLetters and box:GetMaxLetters()
    if max and max > 0 then return max end
    return nil
end

-- Sets waiting for their staged ignore flags to be saved; see
-- EquipmentManagerUI.lua.
ES.pendingSave = {}

-- Sets that carry a -@ suffix but were switched off with the Loadout
-- checkbox, by set name. Saved per character.
local function disabledSets()
    if type(LoadoutsCharDB) ~= "table" then LoadoutsCharDB = {} end
    if type(LoadoutsCharDB.disabled) ~= "table" then LoadoutsCharDB.disabled = {} end
    return LoadoutsCharDB.disabled
end

-- Loadout name of a set, or nil when it has no suffix or is switched off.
function ES.activeLoadoutName(setName)
    local loadoutName = ES.parseLoadoutName(setName)
    if loadoutName and not disabledSets()[setName] then
        return loadoutName
    end
    return nil
end

-- First of ld0, ld1, ... not used by any equipment set.
local function freeLoadoutName()
    local used = {}
    for _, id in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
        local loadoutName = ES.parseLoadoutName((C_EquipmentSet.GetEquipmentSetInfo(id)))
        if loadoutName then used[loadoutName] = true end
    end
    local n = 0
    while used["ld" .. n] do n = n + 1 end
    return "ld" .. n
end

-- Switches a set on or off as a loadout. Switching on adds a " -@ldN"
-- suffix only when the name has none; switching off never renames.
-- (setID, boolean) -> true | (false, reason)
function ES.setLoadout(setID, enabled)
    local name, icon = C_EquipmentSet.GetEquipmentSetInfo(setID)
    if not name then
        return false, "Equipment set not found."
    end
    local disabled = disabledSets()

    if not enabled then
        disabled[name] = true
        ES.pendingSave[setID] = nil
        return true
    end

    ES.pendingSave[setID] = GetTime()
    if ES.parseLoadoutName(name) then
        disabled[name] = nil
        return true
    end

    local newName = name .. " -@" .. freeLoadoutName()
    local max = maxNameLength()
    local length = strlenutf8 and strlenutf8(newName) or #newName
    if max and length > max then
        ES.pendingSave[setID] = nil
        return false, "\"" .. newName .. "\" is longer than the " .. max .. " characters a set name allows. Shorten the set name first."
    end
    disabled[newName] = nil
    C_EquipmentSet.ModifyEquipmentSet(setID, newName, icon)
    return true
end
