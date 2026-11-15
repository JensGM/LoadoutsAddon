local ES = Loadouts.EquipmentSets
local Macros = Loadouts.Macros
local log = Loadouts.log
local t = Loadouts.Tokens
local Shared = Loadouts.Shared

local function itemLink(itemID)
    local _, link = Shared.GetItemInfo(itemID)
    return link or ("item:" .. itemID)
end

local function show()
    local loadouts = ES.getLoadouts()
    local names = {}
    for name in pairs(loadouts) do
        table.insert(names, name)
    end
    table.sort(names)

    if #names == 0 then
        log("always")
            :print("No loadouts. Name an equipment set like ")
            :print("Arms -@2h"):as(t.code)
            :print(" to create the loadout ")
            :print("2h"):as(t.loadout)
            :print(".")
            :flush()
        return
    end

    local l = log("always"):println("Loadouts:"):indent()
    for _, name in ipairs(names) do
        local loadout = loadouts[name]
        l:print(name):as(t.loadout)
            :println(" (set " .. loadout.setName .. "):")
            :indent()
        for slot = 1, 19 do
            local itemID = loadout.items[slot]
            if itemID then
                local slotName = Shared.HumanSlotNames[Shared.SlotLocNames[slot]] or tostring(slot)
                l:print(slotName):as(t.slot)
                    :print(": ")
                    :println(itemLink(itemID))
            end
        end
        l:popIndent()
    end
    l:flush()
end

local function equip(name)
    if name == "" then
        log("error"):print("Loadout name not specified."):flush()
        return
    end
    local ok, reason = ES.equip(name)
    if not ok then
        log("error")
            :print("Loadout ")
            :print(name):as(t.loadout)
            :print(" " .. reason .. ".")
            :flush()
    end
end

local function setLogLevel(levelName)
    local level = Loadouts.logLevels[levelName]
    if not level then
        log("error"):print("Invalid log level: " .. levelName .. ". Use error, always, info or debug."):flush()
        return
    end
    Loadouts.logger.logLevel = level
    LoadoutsDB.logLevel = levelName
    log("always"):print("Log level set to " .. levelName):flush()
end

local function tutorial()
    log("always")
        :println("Loadouts reads your Equipment Manager sets.")
        :println("1. Select a set in the Equipment Manager and tick Loadout.")
        :println("   The set Arms is renamed Arms -@ld0 and becomes the loadout ld0.")
        :println("   Rename the set to choose the loadout name, e.g. Arms -@2h.")
        :println("   Only its main hand, off hand and ranged slots are used.")
        :println("2. Mark a block in any macro:")
        :indent()
        :println("#showtooltip"):as(t.code)
        :println("-@2h"):as(t.code)
        :println("-@"):as(t.code)
        :println("/cast Mortal Strike"):as(t.code)
        :popIndent()
        :println("3. Loadouts fills the block with /equipslot lines and keeps it")
        :println("   in sync whenever the set changes.")
        :flush()
end

local commands = {
    show = {fn = show, help = "", desc = "list loadouts and their weapons"},
    equip = {fn = equip, help = "<loadout>", desc = "equip the loadout's set"},
    refresh = {fn = Macros.refresh, help = "", desc = "rewrite macro blocks now"},
    tutorial = {fn = tutorial, help = "", desc = "how to set things up"},
    loglevel = {fn = setLogLevel, help = "<error|always|info|debug>", desc = "chat verbosity"},
}
local commandOrder = {"show", "equip", "refresh", "tutorial", "loglevel"}

SLASH_LOADOUTS1 = "/loadouts"
SLASH_LOADOUTS2 = "/loadout"
SLASH_LOADOUTS3 = "/ld"
SlashCmdList["LOADOUTS"] = function(msg)
    local command, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local cmd = commands[command]
    if not cmd then
        local l = log("always"):println("Loadouts commands:"):indent()
        for _, name in ipairs(commandOrder) do
            local c = commands[name]
            l:print("/loadouts ")
                :print(name):as(t.cmd)
                :print(" " .. c.help):as(t.args)
                :println(" - " .. c.desc)
        end
        l:flush()
        return
    end
    cmd.fn(rest)
end

-- Addon Compartment (minimap addon dropdown); named in the TOC.
-- Addon code cannot open the character frame on this client: its OnShow
-- handles secret values and errors when run tainted. List loadouts instead.
function Loadouts_OnCompartmentClick()
    show()
end

function Loadouts_OnCompartmentEnter(_, menuButton)
    GameTooltip:SetOwner(menuButton, "ANCHOR_LEFT")
    GameTooltip:AddLine("Loadouts")
    GameTooltip:AddLine("Click: list loadouts in chat", 1, 1, 1)
    GameTooltip:AddLine("/loadouts for commands", 1, 1, 1)
    GameTooltip:Show()
end

function Loadouts_OnCompartmentLeave()
    GameTooltip:Hide()
end

-- Saved settings
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, _, addon)
    if addon ~= "Loadouts" then return end
    self:UnregisterEvent("ADDON_LOADED")
    if type(LoadoutsDB) ~= "table" then
        LoadoutsDB = {}
    end
    LoadoutsDB.minimap = nil -- left over from the LibDBIcon button
    local level = Loadouts.logLevels[LoadoutsDB.logLevel]
    if level then
        Loadouts.logger.logLevel = level
    end
end)
