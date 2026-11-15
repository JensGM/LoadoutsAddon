--[[
Adds a "Loadout" checkbox to Blizzard's Equipment Manager pane. Ticking it
marks the selected set as a loadout (see EquipmentSets.lua) and greys out
every slot except the weapons, using Blizzard's own "ignore slot" state.
--]]

local ES = Loadouts.EquipmentSets
local log = Loadouts.log

local MAX_EQUIPPED_SLOT = 19

local checkbox

local function selectedSet()
    local pane = PaperDollFrame.EquipmentManagerPane
    local setID = pane.selectedSetID
    if not setID then return nil end
    local name, _, _, isEquipped = C_EquipmentSet.GetEquipmentSetInfo(setID)
    if not name then return nil end
    return setID, name, isEquipped
end

-- Blizzard's character slot buttons, by inventory slot.
local slotButtonNames = {
    [1] = "CharacterHeadSlot", [2] = "CharacterNeckSlot", [3] = "CharacterShoulderSlot",
    [4] = "CharacterShirtSlot", [5] = "CharacterChestSlot", [6] = "CharacterWaistSlot",
    [7] = "CharacterLegsSlot", [8] = "CharacterFeetSlot", [9] = "CharacterWristSlot",
    [10] = "CharacterHandsSlot", [11] = "CharacterFinger0Slot", [12] = "CharacterFinger1Slot",
    [13] = "CharacterTrinket0Slot", [14] = "CharacterTrinket1Slot", [15] = "CharacterBackSlot",
    [19] = "CharacterTabardSlot",
}

-- Stage "ignored" on every non-weapon slot; Blizzard stores the staged flags
-- when the set is saved. Only method calls are used here: writing fields on
-- Blizzard's buttons (as PaperDollFrame_IgnoreSlot does) would taint them.
local overlaysForced = false

local function greyNonWeaponSlots()
    overlaysForced = true
    for slot, buttonName in pairs(slotButtonNames) do
        C_EquipmentSet.IgnoreSlotForSave(slot)
        local button = _G[buttonName]
        local texture = button and button.ignoreTexture
        if texture then
            texture:Show()
        end
        -- Blizzard's own "ignored" look is only the red symbol; also grey
        -- the item icon so the slot reads as switched off.
        local icon = button and button.icon
        if icon and icon.SetDesaturated then
            icon:SetDesaturated(true)
        end
    end
end

-- Blizzard only hides the overlay on buttons it marked as ignored itself, so
-- overlays shown above for not-yet-saved flags would linger after the
-- selection changes or the pane closes. Put them back to Blizzard's state.
local function restoreOverlays()
    if not overlaysForced then return end
    overlaysForced = false
    for _, buttonName in pairs(slotButtonNames) do
        local button = _G[buttonName]
        local texture = button and button.ignoreTexture
        if texture then
            texture:SetShown(button.ignored and true or false)
        end
        local icon = button and button.icon
        if icon and icon.SetDesaturated then
            icon:SetDesaturated(false)
        end
    end
end

-- Runs after every refresh of the pane, which resets staged ignore flags
-- to the saved ones.
local function onPaneUpdate()
    local pane = PaperDollFrame.EquipmentManagerPane
    if not checkbox or not pane:IsShown() then return end

    local setID, name, isEquipped = selectedSet()
    local isLoadout = setID ~= nil and ES.activeLoadoutName(name) ~= nil
    checkbox:SetChecked(isLoadout)
    checkbox:SetEnabled(setID ~= nil and not InCombatLockdown())
    checkbox.Text:SetFontObject(setID and "GameFontNormalSmall" or "GameFontDisableSmall")
    if not isLoadout then
        restoreOverlays()
        return
    end

    greyNonWeaponSlots()

    -- A request older than a few seconds means the rename never arrived;
    -- do not save on some later, unrelated refresh.
    local requested = ES.pendingSave[setID]
    if requested and GetTime() - requested > 5 then
        ES.pendingSave[setID] = nil
        requested = nil
    end
    if requested then
        ES.pendingSave[setID] = nil
        if isEquipped then
            -- Wearing the set: saving keeps its weapons and stores the flags.
            C_EquipmentSet.SaveEquipmentSet(setID)
        else
            pane.SaveSet:Enable()
            log("always")
                :print("Loadout marked. To store the greyed-out slots, equip this set and press Save; saving now would replace its weapons with the ones you are wearing.")
                :flush()
        end
    elseif isEquipped then
        -- Blizzard disables Save for the worn set; re-enable it while the
        -- greyed slots are not stored yet.
        local saved = C_EquipmentSet.GetIgnoredSlots(setID) or {}
        for slot = 1, MAX_EQUIPPED_SLOT do
            if not ES.isWeaponSlot(slot) and saved[slot] == false then
                pane.SaveSet:Enable()
                break
            end
        end
    end
end

-- True while the Equipment Manager shows a set that is an active loadout.
local function loadoutSelected()
    local pane = PaperDollFrame.EquipmentManagerPane
    if not checkbox or not pane:IsShown() then return false end
    local setID, name = selectedSet()
    return setID ~= nil and ES.activeLoadoutName(name) ~= nil
end

-- A loadout only carries combat-swappable slots. When any other slot is
-- un-ignored (the "use this slot" entry of a slot's flyout), ignore it again.
local reignoreQueued = false
local function onSlotUnignored(slot)
    if not slotButtonNames[slot] or not loadoutSelected() then return end
    C_EquipmentSet.IgnoreSlotForSave(slot)
    -- Blizzard redraws the slot right after this call, so fix the look on
    -- the next frame.
    if reignoreQueued then return end
    reignoreQueued = true
    C_Timer.After(0, function()
        reignoreQueued = false
        if loadoutSelected() then greyNonWeaponSlots() end
    end)
end

local function onClick(self)
    local setID = selectedSet()
    if not setID then
        self:SetChecked(false)
        return
    end
    local ok, reason = ES.setLoadout(setID, self:GetChecked())
    if not ok then
        self:SetChecked(not self:GetChecked())
        log("error"):print(reason):flush()
        return
    end
    -- A rename fires EQUIPMENT_SETS_CHANGED, which refreshes the pane and
    -- the macros; without a rename nothing fires, so do both here.
    onPaneUpdate()
    Loadouts.Macros.refresh()
end

local function create()
    local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
    if checkbox or not pane or not PaperDollEquipmentManagerPane_Update then return end

    checkbox = CreateFrame("CheckButton", "LoadoutsLoadoutCheckButton", pane, "UICheckButtonTemplate")
    checkbox:SetSize(24, 24)
    checkbox:SetPoint("BOTTOMLEFT", pane.NewSet, "TOPLEFT", 0, -2)
    checkbox.Text = checkbox.Text or checkbox.text or _G[checkbox:GetName() .. "Text"]
    checkbox.Text:SetText("Loadout")
    checkbox:SetScript("OnClick", onClick)
    checkbox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Loadout")
        GameTooltip:AddLine("Use this set's weapons in macros. Every slot except the weapons is ignored, and the set gets a -@ suffix if it has none.", 1, 1, 1, true)
        local _, name = selectedSet()
        local loadout = name and ES.activeLoadoutName(name)
        if loadout then
            GameTooltip:AddLine("Macro block: -@" .. loadout .. " ... -@", 0, 0.94, 0.65)
        end
        GameTooltip:Show()
    end)
    checkbox:SetScript("OnLeave", function() GameTooltip:Hide() end)

    hooksecurefunc("PaperDollEquipmentManagerPane_Update", onPaneUpdate)
    -- Selecting a set also goes through PaperDollEquipmentManagerPane_Update.
    pane:HookScript("OnShow", onPaneUpdate)
    pane:HookScript("OnHide", restoreOverlays)
    hooksecurefunc(C_EquipmentSet, "UnignoreSlotForSave", onSlotUnignored)
    -- "New Set" clears the selection without refreshing the pane.
    hooksecurefunc("PaperDollEquipmentManagerPaneNewSet_OnClick", restoreOverlays)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        create()
    elseif checkbox then
        onPaneUpdate()
    end
end)
