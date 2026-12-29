-- Public API for other addons ("plugins"): MeredanUI_API. mUI's own modules share the internal
-- namespace; plugins get only this narrow, versioned table (ElvUI's lesson: handing out the whole
-- engine makes every internal a public API). Guide with an example: docs/MODULES.md.
--
--   local mUI = MeredanUI_API
--   mUI.RegisterPlugin({ name = "MyPlugin", title = "My plugin", apiVersion = 1,
--       kind = "module",                        -- "module", "integration", "skin" or "theme"
--       addon = "MyPlugin",                     -- your addon folder: author and version come from its TOC
--       defaults = { enabled = true },          -- per mUI profile, see GetSettings
--       init = function(api) ... end,           -- after login and mUI's modules, out of combat
--       build = function(page, api) ... end })  -- own page under "Plugins" in /mui
--
-- API.VERSION only grows; a plugin that asks for more than this mUI has gets a chat note and stays off.
local _, ns = ...
local L = ns.L

local API = { VERSION = 5 } -- 2: SetTalentTooltipHandler; 3: style helpers, Hook/HookScript/After, SetTemporaryCVar, item button decorations, merchant filters, unit frames, action buttons, nameplate info, ToastShown, chat anchor; 4: the rest of the window parts in API.UI, field/hover colours; 5: merchant card line
_G.MeredanUI_API = API

local plugins, order = {}, {}
local loggedIn = false

local KINDS = { module = true, integration = true, skin = true, theme = true }

local function Report(name, err)
    local plugin = plugins[name]
    local label = plugin and plugin.version and (name .. " " .. plugin.version) or name -- version helps bug reports
    ns.Print(L["Plugin %s: %s"], label, tostring(err))
end

-- Skins only switch a look: a checkbox on mUI's Skins page (per profile), off = init never runs
local function SkinEnabled(plugin)
    return not (ns.db and ns.db.pluginSkins and ns.db.pluginSkins[plugin.name] == false)
end

-- Settings of a plugin in the active mUI profile, defaults filled in (deep copies). Read them from init
-- on: before login the profile can still be a stand-in. Switching profiles reloads the UI.
function API.GetSettings(name)
    local plugin = plugins[name]
    if not (ns.db and plugin) then return nil end
    ns.db.plugins = ns.db.plugins or {}
    local settings = ns.db.plugins[name]
    if type(settings) ~= "table" then
        settings = {}
        ns.db.plugins[name] = settings
    end
    if plugin.defaults then ns.ApplyDefaults(settings, plugin.defaults) end
    return settings
end

-- Is one of mUI's modules running? Area = the folder name after "MeredanUI_": "Bags", "Map", "Chat" ...
-- Reliable from init on (modules may load after the plugin's files).
function API.IsModuleLoaded(area) return ns.ModuleLoaded(area) end

-- Run fn now, or right after combat when protected frames can't change; errors are reported
function API.AfterCombat(fn)
    ns.AfterCombat(function()
        local ok, err = pcall(fn)
        if not ok then Report("?", err) end
    end)
end

-- Talent tooltips ---------------------------------------------------------------------------------
-- One handler may take over the description in both talent views (class talents, legacy). It gets
-- the tooltip and { entryID, rank, maxRanks, nextEntryID, nextRank }: rank = learned rank (0 = no point),
-- nextEntryID/nextRank = what the next rank shows (nil at max rank; legacy can use another entry).
-- Returning true means the handler added the description itself: mUI then skips its own and the
-- "Next rank:" block. Set again to replace, nil to remove.
local talentHandler, talentFailed
-- (API 2) Let fn write the description in mUI's talent tooltips; nil removes it. fn(tooltip, talent) returns true when it added the description.
function API.SetTalentTooltipHandler(fn)
    if fn ~= nil and type(fn) ~= "function" then
        error("MeredanUI_API.SetTalentTooltipHandler: function or nil expected", 2)
    end
    talentHandler, talentFailed = fn, false
end

-- For the talent views: true when the plugin's handler drew the description. An error falls back to
-- mUI's own text and is reported once (tooltips redraw on every hover).
function ns.TalentTooltipHandled(tooltip, talent)
    if not talentHandler then return false end
    local ok, result = pcall(talentHandler, tooltip, talent)
    if ok then return result == true end
    if not talentFailed then
        talentFailed = true
        Report("talent tooltip", result) -- the error names the plugin's file
    end
    return false
end

-- The addon folder of the code that called an API function (from the call stack): names the plugin in
-- error notes even where mUI only gets a function (hooks, timers, bag slots ...)
local function CallerAddon()
    local stack = debugstack(3, 3, 0) or ""
    for folder in stack:gmatch("AddOns[/\\]([^/\\]+)[/\\]") do
        if folder ~= "MeredanUI" then return folder end
    end
end

-- A plugin function that mUI calls on its own (tooltips, bag slots, info bar): an error is reported
-- once in chat, then the call quietly returns nil, so a broken plugin can't spam the chat or stop mUI.
-- Every error also goes to the error log of the Developer tools (with the call stack), as the game's
-- own error handler never sees it.
local function Safe(label, fn)
    local failed = false
    local owner = CallerAddon()
    if owner then label = owner .. ": " .. label end
    local stack
    local function Trace(err)
        stack = debugstack(2)
        return err
    end
    return function(...)
        local ok, result = xpcall(fn, Trace, ...)
        if ok then return result end
        if ns.Dev and ns.Dev.AddPluginError then ns.Dev.AddPluginError(label, result, stack) end
        if not failed then
            failed = true
            Report(label, result)
        end
    end
end

local function Check(value, kind, message)
    if type(value) ~= kind then error("MeredanUI_API." .. message, 3) end
end

-- Toasts ------------------------------------------------------------------------------------------
-- A toast in mUI's look. def = { title, text, icon, color = { r, g, b }, quality, key, sticky,
-- tooltip = function(tooltip), onClick = function() }. A key merges toasts: a second one with the
-- same key updates the first. Returns false while mUI's toasts are off; show your own message then.
local function ToastKey(key) return key ~= nil and ("plugin:" .. tostring(key)) or nil end

local function ToastMerge(old, new)
    old.title, old.text, old.icon, old.color, old.quality = new.title, new.text, new.icon, new.color, new.quality
    old.tooltip, old.onClick = new.tooltip, new.onClick
end

-- (API 2) Show a toast in mUI's look; false while mUI's toasts are off.
function API.ShowToast(def)
    Check(def, "table", "ShowToast: table expected")
    if not ns.AddToast then return false end
    local data = {
        title = def.title ~= nil and tostring(def.title) or "",
        text = def.text ~= nil and tostring(def.text) or "",
        icon = def.icon,
        color = type(def.color) == "table" and def.color or nil,
        quality = tonumber(def.quality),
        key = ToastKey(def.key),
        hold = def.sticky and math.huge or nil, -- stays until the player closes it (X on hover)
        closable = def.sticky and true or nil,
        tooltip = type(def.tooltip) == "function" and Safe("toast tooltip", def.tooltip) or nil,
        onClick = type(def.onClick) == "function" and Safe("toast click", def.onClick) or nil,
        merge = ToastMerge,
    }
    return ns.AddToast(data)
end

-- (API 2) Take your toast with this key away.
function API.HideToast(key)
    if ns.RemoveToast and key ~= nil then ns.RemoveToast(ToastKey(key)) end
end

-- (API 2) Is your toast with this key on screen or waiting?
function API.IsToastShown(key)
    return key ~= nil and ns.ToastShown and ns.ToastShown(ToastKey(key)) or false
end

-- Info bar ----------------------------------------------------------------------------------------
-- An own field in the info bar. def = { key, label, icon (texture), text = function() -> string,
-- tooltip = function(tooltip), onClick = function(button, mouseButton), live, enabled }. The player
-- switches it on in the settings (enabled = true: on until they switch it off). live: the text is
-- read every second; otherwise call UpdateInfoBar when it changes.
ns.pluginInfoFields = {}
-- (API 2) Add a field to mUI's info bar; the player switches it on in the settings.
function API.AddInfoBarField(def)
    Check(def, "table", "AddInfoBarField: table expected")
    Check(def.key, "string", "AddInfoBarField: key missing")
    Check(def.text, "function", "AddInfoBarField: text function missing")
    local key = "plugin:" .. def.key
    local text = Safe("info bar field " .. def.key, def.text)
    local field = {
        key = key, label = def.label ~= nil and tostring(def.label) or def.key, texture = def.icon,
        text = function()
            local value = text()
            return value ~= nil and tostring(value) or ""
        end,
        tooltip = type(def.tooltip) == "function" and Safe("info bar tooltip " .. def.key, def.tooltip) or nil,
        click = type(def.onClick) == "function" and Safe("info bar click " .. def.key, def.onClick) or nil,
        anyButton = true, live = def.live == true, defaultOn = def.enabled == true, extra = true,
    }
    for i, old in ipairs(ns.pluginInfoFields) do
        if old.key == key then table.remove(ns.pluginInfoFields, i) break end
    end
    ns.pluginInfoFields[#ns.pluginInfoFields + 1] = field
    if ns.AddInfoBarField then ns.AddInfoBarField(field) end
end

-- (API 2) Redraw the info bar after your field's text changed.
function API.UpdateInfoBar()
    if ns.RefreshInfoBar then ns.RefreshInfoBar() end
end

-- Item tooltips -----------------------------------------------------------------------------------
-- Own lines in mUI's block on item tooltips, after mUI's lines. fn(lines, item): lines has
-- AddLine(text, r, g, b, wrap) and AddDoubleLine(left, right, lr, lg, lb, rr, rg, rb); item =
-- { itemID, link }. Runs only while mUI's tooltip module is on, and only on the main tooltips.
local tipSection
local tipLines = {
    AddLine = function(_, text, r, g, b, wrap)
        if tipSection and text ~= nil then tipSection:AddLine(tostring(text), r, g, b, wrap) end
    end,
    AddDoubleLine = function(_, left, right, lr, lg, lb, rr, rg, rb)
        if tipSection then
            tipSection:AddDoubleLine(tostring(left or ""), tostring(right or ""), lr, lg, lb, rr, rg, rb)
        end
    end,
}
-- (API 2) Add lines to mUI's block on item tooltips. fn(lines, item) with lines:AddLine/AddDoubleLine and item = { itemID, link }.
function API.AddItemTooltipLines(fn)
    Check(fn, "function", "AddItemTooltipLines: function expected")
    local safe = Safe("item tooltip", fn)
    ns.AddTooltipLines(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end -- comparison tooltips are secure
        local id = data and data.id
        if not ns.Readable(id) or type(id) ~= "number" then return end
        local link = data.hyperlink
        if not ns.Readable(link) then link = nil end
        tipSection = ns.TooltipSection(tooltip)
        safe(tipLines, { itemID = id, link = link })
        tipSection = nil
    end)
end

-- Bag slots ---------------------------------------------------------------------------------------
-- A badge on the slots of mUI's bag, bank and guild bank windows. fn(item) -> nil or { text, color =
-- { r, g, b }, icon, position }; item = { itemID, link, quality, count, bag, slot } (no bag and slot
-- in the guild bank), reused for every slot. position: "TOP" (default), "CENTER", "LEFT", "RIGHT",
-- "BOTTOM" or a corner; mUI's own marks sit in the corners. The slot buttons stay mUI's: the badge
-- is drawn on a layer of its own.
ns.bagBadgeHandlers = {}
-- (API 2) Put a badge on the slots of mUI's bag, bank and guild bank windows. fn(item) returns nil or { text, color, icon, position }.
function API.AddBagBadge(fn)
    Check(fn, "function", "AddBagBadge: function expected")
    ns.bagBadgeHandlers[#ns.bagBadgeHandlers + 1] = Safe("bag badge", fn)
    API.RefreshBagBadges()
end

-- (API 2) Redraw the bag badges after your data changed.
function API.RefreshBagBadges()
    if ns.RefreshBags then ns.RefreshBags() end
    if ns.RefreshBank then ns.RefreshBank() end
    if ns.RefreshGuildBank then ns.RefreshGuildBank() end
end

-- Events ------------------------------------------------------------------------------------------
-- mUI tells plugins when something changes while playing. A profile switch always reloads the UI,
-- so it needs no event: read your settings in init.
--   StyleChanged   theme, background opacity or font changed (fn()); the frame material reloads
--                  the UI instead
--   LayoutChanged  the screen layout or the screen size changed; mUI placed its frames again
--                  (fn(layoutID)). Out of combat only: in combat it comes once combat ends.
--   ToastShown     (API 3) a toast just showed (fn(toast)): toast.kind ("roll" for roll results,
--                  else "other"), toast.title, toast.seen (the mouse was over it), toast:StartTimer()
--                  (starts its close countdown now), toast.frame (the frame - look, don't rebuild)
local EVENTS = { StyleChanged = true, LayoutChanged = true, ToastShown = true }
local listeners = {}

-- (API 2) Call fn when something in mUI changes: "StyleChanged" or "LayoutChanged".
function API.On(event, fn)
    if not EVENTS[event] then error("MeredanUI_API.On: unknown event " .. tostring(event), 2) end
    Check(fn, "function", "On: function expected")
    listeners[event] = listeners[event] or {}
    table.insert(listeners[event], Safe("event " .. event, fn))
end

function ns.FirePluginEvent(event, ...)
    for _, fn in ipairs(listeners[event] or {}) do fn(...) end
end

-- Commands ----------------------------------------------------------------------------------------
-- (API 2) Add "/mui name": fn(rest) gets the text after it. help shows in /mui help. Names mUI uses
-- itself (or another plugin took) are refused with a chat note.
function API.AddCommand(name, help, fn)
    Check(name, "string", "AddCommand: name missing")
    Check(fn, "function", "AddCommand: function expected")
    name = name:lower()
    if not name:find("^[%w_-]+$") then error("MeredanUI_API.AddCommand: one word without spaces expected", 2) end
    if ns.CommandExists(name) then return Report(name, L["this /mui command is already taken."]) end
    ns.AddCommand(name, help ~= nil and tostring(help) or "", Safe("/mui " .. name, fn))
end

-- Map pins ----------------------------------------------------------------------------------------
-- Markers on mUI's map window, on one map each. def = { key, mapID, x, y (0-1), icon, size,
-- group, tooltip = function(tooltip), onClick = function(pin, mouseButton) }. The same key again
-- moves or changes the pin. Without onClick a right-click goes up one map, like on mUI's own pins.
-- Only while mUI's map module runs; addons using HereBeDragons-Pins show on mUI's map as well.
ns.pluginMapPins = {}
local function RefreshMapPins() if ns.RefreshPluginMapPins then ns.RefreshPluginMapPins() end end

-- (API 2) Put a pin on mUI's map, or change the pin with this key.
function API.AddMapPin(def)
    Check(def, "table", "AddMapPin: table expected")
    if def.key == nil then error("MeredanUI_API.AddMapPin: key missing", 2) end
    Check(def.mapID, "number", "AddMapPin: mapID missing")
    Check(def.x, "number", "AddMapPin: x missing (0-1)")
    Check(def.y, "number", "AddMapPin: y missing (0-1)")
    local key = tostring(def.key)
    ns.pluginMapPins[key] = {
        key = key, mapID = def.mapID, x = def.x, y = def.y, icon = def.icon or 134400,
        size = tonumber(def.size) or 20, group = def.group,
        tooltip = type(def.tooltip) == "function" and Safe("map pin tooltip", def.tooltip) or nil,
        onClick = type(def.onClick) == "function" and Safe("map pin click", def.onClick) or nil,
    }
    RefreshMapPins()
end

-- (API 2) Take the pin with this key off the map.
function API.RemoveMapPin(key)
    if key == nil then return end
    ns.pluginMapPins[tostring(key)] = nil
    RefreshMapPins()
end

-- (API 2) Take all pins of a group off the map (the group you gave in AddMapPin).
function API.RemoveMapPins(group)
    if group == nil then return end
    for key, pin in pairs(ns.pluginMapPins) do
        if pin.group == group then ns.pluginMapPins[key] = nil end
    end
    RefreshMapPins()
end

-- Nameplate widgets -------------------------------------------------------------------------------
-- An own display on mUI's enemy and friendly nameplates. def = { key, position = "BELOW" (default),
-- "LEFT" or "RIGHT", create = function(widget), update = function(widget, unit, info) }. mUI gives each
-- plate an empty frame per widget (widget): create builds your parts in it once per plate (plates are
-- reused), update runs whenever a plate shows up and when you call UpdateNameplateWidgets. Hide the
-- widget in update where it doesn't fit (friendly units, for example). (API 3) info = { friendly
-- (the plate shows a friendly unit), forces (the Mythic+ forces text below the bar is shown: BELOW
-- shares its row), health (the plate's health bar, for anchoring) }. WoW Forever hides some unit
-- values from addons: check issecretvalue before you compare or calculate.
ns.pluginNameplateWidgets = {}
local NAMEPLATE_POSITIONS = { BELOW = true, LEFT = true, RIGHT = true }

-- (API 2) Add an own display to mUI's nameplates.
function API.AddNameplateWidget(def)
    Check(def, "table", "AddNameplateWidget: table expected")
    Check(def.key, "string", "AddNameplateWidget: key missing")
    Check(def.update, "function", "AddNameplateWidget: update function missing")
    local widget = {
        key = "plugin:" .. def.key,
        position = NAMEPLATE_POSITIONS[def.position] and def.position or "BELOW",
        create = type(def.create) == "function" and Safe("nameplate widget " .. def.key, def.create) or nil,
        update = Safe("nameplate widget " .. def.key, def.update),
    }
    for i, old in ipairs(ns.pluginNameplateWidgets) do
        if old.key == widget.key then table.remove(ns.pluginNameplateWidgets, i) break end
    end
    ns.pluginNameplateWidgets[#ns.pluginNameplateWidgets + 1] = widget
    API.UpdateNameplateWidgets()
end

-- (API 2) Run every widget's update again on the plates shown now (e.g. after UNIT_TARGET).
function API.UpdateNameplateWidgets()
    if ns.UpdateNameplateWidgets then ns.UpdateNameplateWidgets() end
end

-- The mUI look ------------------------------------------------------------------------------------
API.UI = {
    Text = function(...) return ns.UI.Text(...) end,             -- (parent, size, justify, color)
    Button = function(...) return ns.UI.Button(...) end,         -- (parent, label, onClick, width)
    IconButton = function(...) return ns.UI.IconButton(...) end, -- (parent, iconName, onClick, size)
    Icon = function(...) return ns.UI.Icon(...) end,             -- (parent, iconName, size, color)
    Box = function(...) return ns.UI.Box(...) end,               -- (frame, Colors().panel, true): window background
    AddClearButton = function(...) return ns.UI.AddClearButton(...) end, -- (editBox, onClear): X inside a search box
    -- (API 4) the rest of mUI's window parts
    Title = function(...) return ns.UI.Title(...) end,           -- (parent, size, justify): heading font
    EditBox = function(...) return ns.UI.EditBox(...) end,       -- (parent, height): flat input
    ArrowButton = function(...) return ns.UI.ArrowButton(...) end, -- (parent, direction, onClick, size): arrow button for paging, direction "left" or "right"
    LabelCheck = function(...) return ns.UI.LabelCheck(...) end, -- (parent, label, onClick): checkbox with text, onClick(button, checked)
    OpenList = function(...) return ns.UI.OpenList(...) end,     -- (owner, items, selected, onSelect, opts): dropdown list, items = { { value, label } }, onSelect(value)
    CloseList = function(...) return ns.UI.CloseList(...) end,   -- (): closes the dropdown list
    ScrollArea = function(...) return ns.UI.ScrollArea(...) end, -- (parent): scroll area, build into area.child, then area:SetContentHeight(h)
    Card = function(...) return ns.UI.Card(...) end,             -- (frame): list entry plate
    CardTint = function(...) return ns.UI.CardTint(...) end,     -- (card): returns a tint for hover and selection
    CardTintState = function(...) return ns.UI.CardTintState(...) end, -- (tint, selected, hover): shows the tint for that state
    ShowHelp = function(...) return ns.UI.ShowHelp(...) end,     -- (owner, text): mUI's help tooltip
    HideHelp = function(...) return ns.UI.HideHelp(...) end,     -- (): hides the help tooltip
}
-- deep mUI window frame around a frame (the material the player chose)
function API.RuneFrame(frame, opts) return ns.RuneFrame(frame, opts) end
-- font string in mUI's font: (parent, size, justify, flags)
function API.CreateText(parent, size, justify, flags) return ns.CreateText(parent, size, justify, flags) end
-- font file for a role: "body" or "display" (Cinzel headings)
function API.Font(role) return ns.FontFor(role or "body") end
-- colours as { r, g, b }; panel = the window background { r, g, b, a } (pass it to UI.Box)
-- (API 3) frameLine = thin lines and dividers in the frame material (bronze, iron or class metal),
-- itemEdge = the edge of item frames; both follow the player's "Frame" setting
function API.Colors()
    local UI = ns.UI
    return { accent = UI.ACCENT, text = UI.TEXT, muted = UI.MUTED, heading = UI.HEADING,
        panel = ns.STYLE and ns.STYLE.panelColor, frameLine = ns.BRONZE, itemEdge = ns.ITEM_EDGE,
        field = UI.FIELD, hover = UI.HOVER } -- (API 4) fill of buttons and inputs, and on hover
end

-- (API 3) Pixel-exact sizes: Snap(value) rounds a size to whole screen pixels (at least one pixel),
-- PixelSize() is one screen pixel in UI units. Use them for lines and borders, or they blur.
function API.Snap(value) return ns.Snap(value) end
-- (API 3) One screen pixel in UI units: the width of mUI's thin lines.
function API.PixelSize() return ns.PixelSize() end
-- (API 3) mUI's 1 px border around a frame: inside = drawn inside its edges (clipped lists keep it),
-- thickness in pixels (default mUI's). Returns the four edge textures (recolour with SetVertexColor).
function API.AddBorder(frame, inside, thickness) return ns.AddBorder(frame, inside, thickness) end
-- (API 3) mUI's flat icons by name ("Close", "Check", "Search" ...) on a texture; recolour with SetVertexColor
function API.SetIcon(texture, name) return ns.SetIcon(texture, name) end
-- (API 3) the same icon as text markup for font strings: (name, size, { r, g, b }, yOffset)
function API.IconMarkup(name, size, color, yOffset) return ns.UI.IconMarkup(name, size, color, yOffset) end
-- (API 3) true when the player chose mUI's 3D icon set (Settings > Look): then use the icon names with
-- "3D" at the end, they are painted and not recoloured
function API.Icons3D() return ns.Icons3D() end
-- (API 3) how far RuneFrame's frame reaches beyond the window: keep that much room to the screen edge
-- (SetClampRectInsets) and to neighbours
function API.WindowFrameReach() return ns.WindowFrameReach() end

-- Hooks, timers, settings ------------------------------------------------------------------------

-- (API 3) Like hooksecurefunc: Hook(table, "Method", fn) or Hook("GlobalFunction", fn). An error in fn comes
-- as one chat note naming the plugin instead of a Lua error on every call.
function API.Hook(target, method, fn)
    if type(target) == "string" then -- global function: Hook("FunctionName", fn)
        Check(method, "function", "Hook: function expected")
        return ns.Hook("Plugin hook " .. target, target, Safe("hook " .. target, method))
    end
    Check(method, "string", "Hook: method name expected")
    Check(fn, "function", "Hook: function expected")
    return ns.Hook("Plugin hook " .. method, target, method, Safe("hook " .. method, fn))
end
-- (API 3) Like frame:HookScript(script, fn), errors as one chat note naming the plugin.
function API.HookScript(frame, script, fn)
    Check(script, "string", "HookScript: script name expected")
    Check(fn, "function", "HookScript: function expected")
    return ns.HookScript(frame, script, "Plugin " .. script, Safe("script " .. script, fn))
end
-- (API 3) Like C_Timer.After(seconds, fn), errors as one chat note naming the plugin.
function API.After(seconds, fn)
    Check(fn, "function", "After: function expected")
    return ns.After("Plugin timer", seconds or 0, Safe("timer", fn))
end
-- (API 3) A Blizzard setting (CVar) only while the plugin wants it: value = the temporary value, nil = back
-- to the player's own.
function API.SetTemporaryCVar(name, value)
    Check(name, "string", "SetTemporaryCVar: CVar name expected")
    return ns.LookCVar(name, value ~= nil and tostring(value) or nil)
end

-- Item buttons in mUI's bag, bank and guild bank windows ---------------------------------------
ns.itemButtonDecorators = {}
-- (API 3) fn(button, item) runs for every slot of the bag, bank and guild bank windows each time mUI draws
-- it; item = { itemID, link, quality, count, bag, slot, where = "bags", "bank" or "guildbank" } or nil for an
-- empty slot (hide your parts then). The table is reused: read it, don't keep it. Hang your own parts on
-- the button once; the button stays mUI's.
function API.AddItemButtonDecoration(fn)
    Check(fn, "function", "AddItemButtonDecoration: function expected")
    ns.itemButtonDecorators[#ns.itemButtonDecorators + 1] = Safe("item button", fn)
    API.RefreshItemButtons()
end
-- (API 3) Draw the slots again after your data changed (also redraws the bag badges).
function API.RefreshItemButtons() API.RefreshBagBadges() end

-- Merchant window --------------------------------------------------------------------------------
ns.merchantPlugins = {}
-- (API 3) Filter, sort and an own bar on the shop page of mUI's merchant window. def = { key, filter =
-- function(item) -> false hides it, sort = function(a, b) -> true when a comes first (the first plugin with
-- a sort wins), bar = function(parent) builds a bar once and returns its height, showBar = function() ->
-- the bar shows under the search box while true, (API 5) line = function(item) -> text added to the grey
-- line under the item's name, nil adds nothing }. item = { index (merchant index for
-- GetMerchantItemInfo/BuyMerchantItem), link, name, price, count, quality, usable }.
function API.AddMerchantFilter(def)
    Check(def, "table", "AddMerchantFilter: table expected")
    Check(def.key, "string", "AddMerchantFilter: key missing")
    local entry = { key = def.key,
        filter = type(def.filter) == "function" and Safe("merchant filter " .. def.key, def.filter) or nil,
        sort = type(def.sort) == "function" and Safe("merchant sort " .. def.key, def.sort) or nil,
        bar = type(def.bar) == "function" and Safe("merchant bar " .. def.key, def.bar) or nil,
        showBar = type(def.showBar) == "function" and Safe("merchant bar " .. def.key, def.showBar) or nil,
        line = type(def.line) == "function" and Safe("merchant line " .. def.key, def.line) or nil }
    for i, old in ipairs(ns.merchantPlugins) do
        if old.key == entry.key then table.remove(ns.merchantPlugins, i) break end
    end
    ns.merchantPlugins[#ns.merchantPlugins + 1] = entry
    API.RefreshMerchant()
end
-- (API 3) Apply the merchant filters again after your choices changed.
function API.RefreshMerchant() if ns.RefreshMerchant then ns.RefreshMerchant() end end

-- Frames of mUI ----------------------------------------------------------------------------------

-- (API 3) mUI's unit frame for a unit: "player", "target", "targettarget", "pet", "focus", "boss1".."boss5",
-- "arena1".."arena5", or nil (module off, frame not built). Hang own parts on it; don't move or resize it.
function API.GetUnitFrame(unit)
    for _, list in ipairs({ ns.frames, ns.smallFrames, ns.sideFrames }) do
        if type(list) == "table" and list[unit] then return list[unit] end
    end
end
API.ACTION_BUTTON_PREFIX = "MeredanUIBar"
-- (API 3) mUI's action buttons (LibActionButton) in bar order. Their names: ACTION_BUTTON_PREFIX .. bar ..
-- "Button" .. slot (e.g. MeredanUIBar1Button1) - what bar addons like ManaRise ask for.
function API.GetActionButtons()
    local list = {}
    for bar = 1, 10 do
        for slot = 1, 12 do
            local button = _G[API.ACTION_BUTTON_PREFIX .. bar .. "Button" .. slot]
            if button then list[#list + 1] = button end
        end
    end
    return list
end
-- (API 3) The frame mUI's chat sits in (its position and size); nil while the chat module is off.
function API.GetChatAnchor() return _G.MeredanUIChatAnchor end

-- Registration ------------------------------------------------------------------------------------

-- one frame after login: mUI's modules build their frames at login too (after the base)
local function RunInit(plugin)
    if not plugin.init or plugin.started then return end
    if plugin.kind == "skin" and not SkinEnabled(plugin) then return end
    plugin.started = true
    ns.After("Timer Plugins.lua:527", 0, function()
        ns.AfterCombat(function()
            local ok, err = pcall(plugin.init, API)
            if not ok then Report(plugin.name, err) end
        end)
    end)
end

function API.RegisterPlugin(def)
    if type(def) ~= "table" or type(def.name) ~= "string" or def.name == "" then
        error("MeredanUI_API.RegisterPlugin: name missing", 2)
    end
    if def.name:find("^MeredanUI") then
        error("MeredanUI_API.RegisterPlugin: names starting with MeredanUI are mUI's own", 2)
    end
    if plugins[def.name] then return Report(def.name, L["registered twice, the second one is ignored."]) end
    if (tonumber(def.apiVersion) or 1) > API.VERSION then
        Report(def.name, L["needs a newer mUI, please update mUI."])
        return
    end
    local addon = type(def.addon) == "string" and def.addon or def.name
    local function Meta(field)
        local ok, value = pcall(C_AddOns.GetAddOnMetadata, addon, field)
        return ok and value ~= "" and value or nil
    end
    local plugin = { name = def.name, title = def.title or def.name, defaults = def.defaults,
        kind = KINDS[def.kind] and def.kind or "module", apiVersion = tonumber(def.apiVersion) or 1,
        author = type(def.author) == "string" and def.author or Meta("Author"),
        version = type(def.version) == "string" and def.version or Meta("Version"),
        init = type(def.init) == "function" and def.init or nil,
        build = type(def.build) == "function" and def.build or nil }
    if plugin.kind == "skin" then plugin.build = nil end -- skins: only the checkbox on the Skins page
    plugins[def.name] = plugin
    order[#order + 1] = plugin
    if loggedIn then RunInit(plugin) end -- registered late (load on demand): start right away
end

-- All registered plugins for the settings window (Modules overview, Skins page)
function ns.PluginList()
    local list = {}
    for _, plugin in ipairs(order) do
        list[#list + 1] = { name = plugin.name, title = plugin.title, kind = plugin.kind,
            author = plugin.author, version = plugin.version, apiVersion = plugin.apiVersion }
    end
    return list
end
function ns.PluginSkinEnabled(name)
    local plugin = plugins[name]
    return plugin and SkinEnabled(plugin) or false
end
function ns.SetPluginSkinEnabled(name, on)
    ns.db.pluginSkins = ns.db.pluginSkins or {}
    ns.db.pluginSkins[name] = (not on) and false or nil
end

-- Settings pages of the plugins for Config/Options.lua (built when the window is created; a plugin
-- registered after that shows up after a reload)
function ns.PluginPages()
    local pages = {}
    for i, plugin in ipairs(order) do
        if plugin.build then
            pages[#pages + 1] = {
                key = "plugin:" .. plugin.name, label = plugin.title, group = i == 1 and L["Plugins"] or nil,
                build = function(page)
                    local ok, err = pcall(plugin.build, page, API)
                    if not ok then Report(plugin.name, err) end
                    -- the page's getters are the plugin's too: a failing one must not stop the window
                    local refresh = page.Refresh
                    page.Refresh = function(self, ...)
                        local fine, problem = pcall(refresh, self, ...)
                        if not fine then Report(plugin.name, problem) end
                    end
                end,
            }
        end
    end
    -- a group heading only on the first page that is really listed
    if pages[1] then pages[1].group = L["Plugins"] end
    return pages
end

ns:On("PLAYER_LOGIN", "Plugins.lua:608", function()
    loggedIn = true
    for _, plugin in ipairs(order) do RunInit(plugin) end
end)
