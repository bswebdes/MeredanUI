-- Item use taint check. Blizzard's right-click on a bag item (ContainerFrameItemButton_OnClick) reads
-- only a handful of tables before it calls UseContainerItem. When the game blocks that call, this
-- lists which of those values are tainted and by whom (issecurevariable), so the source can be found
-- without guessing. Runs on its own when MeredanUI gets blamed for UseContainerItem; "/mui taint"
-- runs it by hand. The last report is kept in MeredanUIDB.taintReport.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

local MAX_LINES = 80

local function Collect()
    local lines, seen = {}, {}
    local function Add(text)
        if not seen[text] and #lines < MAX_LINES then
            seen[text] = true
            lines[#lines + 1] = text
        end
    end
    local function Field(t, key, label)
        if type(t) ~= "table" then return end
        local ok, by = issecurevariable(t, key)
        if not ok then Add(("%s (%s)"):format(label, by or "?")) end
    end
    local function Global(name)
        local ok, by = issecurevariable(name)
        if not ok then Add(("_G.%s (%s)"):format(name, by or "?")) end
    end
    local function AllKeys(t, label)
        if type(t) ~= "table" then return end
        for key in pairs(t) do
            if type(key) == "string" then Field(t, key, label .. "." .. key) end
        end
    end

    -- globals the click path reads
    for _, name in ipairs({ "ContainerFrameItemButton_OnClick", "ContainerFrameItemButtonMixin", "MerchantFrame_ResetRefundItem",
        "MerchantFrame_SetRefundItem", "ContainerFrame_GetExtendedPriceString", "BankUtil_IsAccountBankDepositRefundable",
        "ItemLocation", "ItemLocationMixin", "CreateFromMixins", "Mixin", "IsModifiedClick", "ItemButtonUtil", "MerchantFrame",
        "BankFrame", "BankPanel", "AuctionHouseFrame", "GuildBankFrame", "MailFrame", "TradeFrame", "StackSplitFrame",
        "EventRegistry", "C_Container", "C_Item", "C_Bank", "C_AuctionHouse", "C_Spell", "C_ItemSocketInfo",
        "C_MountJournal", "Enum", "ITEM_SELECTION_SOURCE_BAG", "SetPendingItemSelectionSourceSecure",
        "AzeriteRespecFrame", "RuneforgeFrame", "AuctionFrame", "ItemUpgradeFrame", "ObliterumForgeFrame",
        "ChallengesKeystoneFrame", "CollectionsJournal", "SpellCanTargetItem", "SpellCanTargetItemID", "GetCursorInfo",
        "C_Cursor", "CursorHasItem", "ContainerFrame_IsAccountBankTab", "StaticPopup_Show", "C_ArtifactUI",
        "IsModifiedClick", "ItemButtonUtil", "MerchantFrame_ConfirmExtendedItemCost", "MerchantFrame_ConfirmHighCostItem" }) do
        Global(name)
    end
    -- table fields and methods on that path
    AllKeys(ContainerFrameItemButtonMixin, "ContainerFrameItemButtonMixin")
    AllKeys(ItemLocation, "ItemLocation")
    AllKeys(ItemLocationMixin, "ItemLocationMixin")
    AllKeys(ItemButtonUtil, "ItemButtonUtil")
    for _, key in ipairs({ "UseContainerItem", "GetContainerItemInfo", "GetContainerItemPurchaseInfo" }) do
        Field(C_Container, key, "C_Container." .. key)
    end
    Field(C_Item, "DoesItemExist", "C_Item.DoesItemExist")
    Field(C_Item, "CanBeRefunded", "C_Item.CanBeRefunded")
    Field(C_Bank, "CanUseBank", "C_Bank.CanUseBank")
    Field(C_AuctionHouse, "IsSellItemValid", "C_AuctionHouse.IsSellItemValid")
    Field(C_Spell, "TargetSpellIsEnchanting", "C_Spell.TargetSpellIsEnchanting")
    Field(Enum, "BankType", "Enum.BankType")
    if MerchantFrame then
        for _, key in ipairs({ "selectedTab", "refundItem", "refundItemEquipped" }) do Field(MerchantFrame, key, "MerchantFrame." .. key) end
    end
    if BankFrame then
        for _, key in ipairs({ "GetActiveBankType", "BankPanel" }) do Field(BankFrame, key, "BankFrame." .. key) end
        local panel = BankFrame.BankPanel
        for _, key in ipairs({ "bankType", "GetActiveBankType" }) do Field(panel, key, "BankPanel." .. key) end
    end
    if AuctionHouseFrame then
        for _, key in ipairs({ "displayMode", "IsListingAuctions", "GetDisplayMode", "SetPostItem" }) do
            Field(AuctionHouseFrame, key, "AuctionHouseFrame." .. key)
        end
    end
    -- our item buttons: the template's methods and bagID on each button, its holder's ID
    local mixin = ContainerFrameItemButtonMixin or {}
    for bag = -3, 40 do
        for slot = 1, 200 do
            local button = _G["MeredanUIBagItem" .. bag .. "_" .. slot] or _G["MeredanUIBankItem" .. bag .. "_" .. slot]
            if button then
                -- count, hasItem and readable are written by our UpdateButton on purpose (always tainted)
                -- and the click path does not read them, so they are not listed
                Field(button, "bagID", "button.bagID")
                for key in pairs(mixin) do
                    if type(key) == "string" then Field(button, key, "button." .. key) end
                end
            end
        end
    end

    -- fields of the frames the click path asks (our own keys start with "mui")
    for _, name in ipairs({ "MerchantFrame", "BankFrame", "AuctionHouseFrame", "StackSplitFrame", "MailFrame",
        "TradeFrame", "GuildBankFrame" }) do
        local frame = _G[name]
        if type(frame) == "table" then
            for key in pairs(frame) do
                if type(key) == "string" and not key:find("^mui") then Field(frame, key, name .. "." .. key) end
            end
        end
    end
    -- every other global MeredanUI has written to: the click path may reach one we did not think of
    for key in pairs(_G) do
        if type(key) == "string" and not key:find("^MeredanUI") and not key:find("^SLASH_")
            and not key:find("^BINDING_") then
            local ok, by = issecurevariable(key)
            if not ok and by and by:find("^MeredanUI") then Add("_G." .. key .. " (" .. by .. ", global)") end -- base or a module
        end
    end

    -- parked Blizzard frames still "shown" outside an interaction send the click into their branch
    local interacting = C_PlayerInteractionManager and C_PlayerInteractionManager.IsInteractingWithNpcOfType
    local types = Enum.PlayerInteractionType or {}
    for name, kind in pairs({ MerchantFrame = "Merchant", AuctionHouseFrame = "Auctioneer", BankFrame = "Banker",
        GuildBankFrame = "GuildBanker", MailFrame = "MailInfo" }) do
        local frame = _G[name]
        if frame and frame:IsShown() and interacting and types[kind] and not interacting(types[kind]) then
            Add(name .. " still shown without an interaction")
        end
    end
    return lines
end

local function Report(reason)
    local lines = Collect()
    ns.Print("Item use check (%s): %s", reason, #lines == 0 and "nothing tainted found" or (#lines .. " tainted"))
    for _, line in ipairs(lines) do print("   " .. line) end
    if MeredanUIDB then
        MeredanUIDB.taintReport = { time = date("%Y-%m-%d %H:%M:%S"), reason = reason, combat = InCombatLockdown(), lines = lines }
    end
end

local reported
local function OnBlocked(_, addon, func)
    if not (addon and addon:find("^MeredanUI")) or not (func and func:find("UseContainerItem")) or reported then return end
    reported = true -- once per session; the state stays until reload anyway
    Report(func)
end
ns:On("ADDON_ACTION_FORBIDDEN", "TaintCheck.lua:138", OnBlocked)
ns:On("ADDON_ACTION_BLOCKED", "TaintCheck.lua:139", OnBlocked)

-- hidden from /mui help, but usable by players when asked for it
ns.AddCommand("taint", nil, function() Report("manual") end)
