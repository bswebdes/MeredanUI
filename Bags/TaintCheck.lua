-- Bag item use blocked (ADDON_ACTION_FORBIDDEN UseContainerItem): name the Blizzard state that
-- carries our taint. Only reads (issecurevariable), so it changes nothing itself. Lists what
-- Blizzard's ContainerFrameItemButton_OnClick reads before C_Container.UseContainerItem.
-- Prints once per session on the block; /mui taint (developer mode) prints on demand.
local _, ns = ...

local FIELDS = {
    { "BankFrame", "BankPanel" }, { "BankFrame", "GetActiveBankType" }, { "BankPanel", "bankType" },
    { "BankPanel", "GetActiveBankType" }, { "MerchantFrame", "selectedTab" }, { "StackSplitFrame", "owner" },
    { "ItemButtonUtil", "MarkItemSelectionFromBag" }, { "ItemLocation", "CreateFromBagAndSlot" },
    { "ContainerFrameItemButtonMixin", "OnClick" }, { "ContainerFrameItemButtonMixin", "GetBagID" },
    { "ContainerFrameSettingsManager", "TokenTrackerOwner" }, { "ContainerFrameSettingsManager", "filterFlags" },
    { "C_Container", "UseContainerItem" }, { "AuctionHouseFrame", "SetPostItem" },
}
local GLOBALS = {
    "BankFrame", "BankPanel", "MerchantFrame", "MailFrame", "TradeFrame", "GuildBankFrame", "AuctionHouseFrame",
    "StackSplitFrame", "ItemButtonUtil", "ItemLocation", "C_Container", "IsModifiedClick",
    "ContainerFrameItemButton_OnClick", "MerchantFrame_ResetRefundItem", "BankUtil_IsAccountBankDepositRefundable",
    "FRAME_THAT_OPENED_BAGS",
}
-- fields of our own item buttons that the click handler reads (first visible button of each kind)
local BUTTON_FIELDS = { "bagID", "OnClick", "OnModifiedClick", "GetBagID", "SplitStack" }

local function Check(list, label, t, key)
    local ok, secure, by = pcall(issecurevariable, t, key)
    if ok and not secure then list[#list + 1] = ("%s (%s)"):format(label, by or "?") end
end

local function FirstButton(prefix)
    for bag = 0, 12 do
        for slot = 1, 40 do
            local b = _G[prefix .. bag .. "_" .. slot]
            if b and b:IsVisible() then return b end
        end
    end
end

local function Tainted()
    local list = {}
    for _, name in ipairs(GLOBALS) do Check(list, name, _G, name) end
    for _, f in ipairs(FIELDS) do
        local t = _G[f[1]]
        if type(t) == "table" then Check(list, f[1] .. "." .. f[2], t, f[2]) end
    end
    for _, prefix in ipairs({ "MeredanUIBagItem", "MeredanUIBankItem" }) do
        local b = FirstButton(prefix)
        if b then
            for _, key in ipairs(BUTTON_FIELDS) do Check(list, b:GetName() .. "." .. key, b, key) end
        end
    end
    return list
end

local function Report(reason)
    local list = Tainted()
    if #list == 0 then
        ns.Print("Taint check (%s): no watched Blizzard variable is tainted.", reason)
    else
        ns.Print("Taint check (%s): %s", reason, table.concat(list, ", "))
    end
end

local reported
ns:On("ADDON_ACTION_FORBIDDEN", function(_, addon, func)
    if reported or addon ~= "MeredanUI" or not (func and func:find("UseContainerItem", 1, true)) then return end
    reported = true
    Report("item use blocked")
end)

ns.AddCommand("taint", nil, function() Report("manual") end, true)
