--[[
Macro blocks. In any macro, the lines

    -@2h
    -@

mark a block owned by this addon. Everything between them is replaced with
/equipslot lines for the weapons of the loadout "2h".
--]]

Loadouts.Macros = {}
local M = Loadouts.Macros
local ES = Loadouts.EquipmentSets
local log = Loadouts.log
local t = Loadouts.Tokens
local GetItemInfo = Loadouts.Shared.GetItemInfo

local MAX_MACRO_INDEX = 256
local MAX_MACRO_LENGTH = 255
local MAX_TAG_LENGTH = 4

-- Set when a block had to fall back to item:<id> because the item name
-- was not cached; cleared by a full refresh.
local hasUncachedNames = false
local uncachedItems = {}

-- Name usable in /equipslot; item:<id> works when the name is not cached.
local function macroItemName(itemID)
    local name = GetItemInfo(itemID)
    if name then return name end
    hasUncachedNames = true
    uncachedItems[itemID] = true
    return "item:" .. itemID
end

-- (loadoutName, {[slot] = itemID}) -> block text
function M.buildBlock(loadoutName, items)
    local slots = {}
    for slot in pairs(items) do
        table.insert(slots, slot)
    end
    table.sort(slots)

    local lines = {"-@" .. loadoutName}
    for _, slot in ipairs(slots) do
        table.insert(lines, "/equipslot " .. slot .. " " .. macroItemName(items[slot]))
    end
    table.insert(lines, "-@")
    return table.concat(lines, "\n")
end

local function trim(s)
    return (s:match("^%s*(.-)%s*$"))
end

-- A line "-@<tag>" opens a block and a line "-@" closes it.
local function openerTag(line)
    local tag = trim(line):match("^%-@%s*(.+)$")
    return tag
end

local function isCloser(line)
    return trim(line) == "-@"
end

-- void -> list of {index, name, body} for macros with any marker line
function M.findMacros()
    local macros = {}
    for i = 1, MAX_MACRO_INDEX do
        local name, _, body = GetMacroInfo(i)
        if body and ("\n" .. body):find("\n%s*%-@") then
            table.insert(macros, {index = i, name = name, body = body})
        end
    end
    return macros
end

-- Warnings are printed once per key until the problem goes away.
local warned = {}
local seen = {}
local function warn(key, build)
    seen[key] = true
    if warned[key] then return end
    warned[key] = true
    build(log("error")):flush()
end

local function macroWarning(macro)
    return function(l)
        return l:print("Macro "):print(macro.name):as(t.macro)
    end
end

-- Returns the macro body with every complete block rewritten. Blocks need
-- both marker lines; a lone marker is reported and left alone.
local function rewrite(macro, loadouts, setsLoaded)
    local lines = {strsplit("\n", macro.body)}
    local out = {}
    local start = macroWarning(macro)
    local i = 1
    while i <= #lines do
        local line = lines[i]
        local tag = openerTag(line)
        if tag then
            -- The closing line must come before any other opening line.
            local close
            for j = i + 1, #lines do
                if isCloser(lines[j]) then close = j break end
                if openerTag(lines[j]) then break end
            end

            if (strlenutf8 and strlenutf8(tag) or #tag) > MAX_TAG_LENGTH then
                warn("tag:" .. macro.name .. ":" .. tag, function(l)
                    return start(l):print(" uses the tag ")
                        :print("-@" .. tag):as(t.code)
                        :print(", which is longer than " .. MAX_TAG_LENGTH .. " characters. Short tags leave more room in the macro.")
                end)
            end

            local loadout = loadouts[tag]
            if not close then
                warn("unclosed:" .. macro.name .. ":" .. tag, function(l)
                    return start(l):print(" has ")
                        :print("-@" .. tag):as(t.code)
                        :print(" without a closing ")
                        :print("-@"):as(t.code)
                        :print(" line. Add one on its own line below it; that part was left alone.")
                end)
                table.insert(out, line)
                i = i + 1
            elseif not loadout then
                -- At login, macros can load before equipment sets do.
                if setsLoaded then
                    warn("unknown:" .. macro.name .. ":" .. tag, function(l)
                        return start(l):print(" uses loadout ")
                            :print(tag):as(t.loadout)
                            :print(", but no equipment set named ")
                            :print("<name> -@" .. tag):as(t.code)
                            :print(" has Loadout ticked. Block left unchanged.")
                    end)
                end
                for j = i, close do table.insert(out, lines[j]) end
                i = close + 1
            else
                table.insert(out, M.buildBlock(tag, loadout.items))
                i = close + 1
            end
        else
            if isCloser(line) then
                warn("stray:" .. macro.name, function(l)
                    return start(l):print(" has a ")
                        :print("-@"):as(t.code)
                        :print(" line with no ")
                        :print("-@<tag>"):as(t.code)
                        :print(" line above it; that line was left alone.")
                end)
            end
            table.insert(out, line)
            i = i + 1
        end
    end
    return table.concat(out, "\n")
end

local function updateMacro(macro, loadouts, setsLoaded)
    local newBody = rewrite(macro, loadouts, setsLoaded)
    if newBody == macro.body then return end

    if #newBody > MAX_MACRO_LENGTH then
        warn("long:" .. macro.name, function(l)
            return macroWarning(macro)(l)
                :print(" would be " .. #newBody .. " characters with its loadout lines (limit "
                    .. MAX_MACRO_LENGTH .. "). Not updated.")
        end)
        return
    end

    EditMacro(macro.index, macro.name, nil, newBody)
    log("info")
        :print("Updated macro ")
        :print(macro.name):as(t.macro)
        :flush()
end

local pending = false   -- a refresh was requested during combat
local updating = false  -- guards against UPDATE_MACROS fired by our own EditMacro

function M.refresh()
    if updating then return end
    -- Macros cannot be edited in combat; retry once combat ends.
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    updating = true
    hasUncachedNames = false
    wipe(uncachedItems)
    local ok, err = pcall(function()
        local macros = M.findMacros()
        local loadouts = ES.getLoadouts()
        local setsLoaded = #(C_EquipmentSet.GetEquipmentSetIDs() or {}) > 0
        wipe(seen)
        for _, macro in ipairs(macros) do
            updateMacro(macro, loadouts, setsLoaded)
        end
        -- Forget warnings whose problem is gone, so they can fire again.
        for key in pairs(warned) do
            if not seen[key] then warned[key] = nil end
        end
    end)
    updating = false
    if not ok then error(err, 0) end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("EQUIPMENT_SETS_CHANGED")
frame:RegisterEvent("UPDATE_MACROS")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
frame:SetScript("OnEvent", function(_, event, itemID)
    if event == "PLAYER_REGEN_ENABLED" then
        if pending then M.refresh() end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        -- This event fires for every item the client loads; only react to
        -- the ones a macro block is waiting for.
        if hasUncachedNames and uncachedItems[itemID] then M.refresh() end
    else
        M.refresh()
    end
end)
