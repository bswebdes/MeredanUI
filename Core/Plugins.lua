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

local API = { VERSION = 2 } -- 2: SetTalentTooltipHandler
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

-- The mUI look ------------------------------------------------------------------------------------
API.UI = {
    Text = function(...) return ns.UI.Text(...) end,             -- (parent, size, justify, color)
    Button = function(...) return ns.UI.Button(...) end,         -- (parent, label, onClick, width)
    IconButton = function(...) return ns.UI.IconButton(...) end, -- (parent, iconName, onClick, size)
    Icon = function(...) return ns.UI.Icon(...) end,             -- (parent, iconName, size, color)
    Box = function(...) return ns.UI.Box(...) end,               -- (frame, Colors().panel, true): window background
    AddClearButton = function(...) return ns.UI.AddClearButton(...) end, -- X inside a search box
}
-- deep mUI window frame around a frame (the material the player chose)
function API.RuneFrame(frame, opts) return ns.RuneFrame(frame, opts) end
-- font string in mUI's font: (parent, size, justify, flags)
function API.CreateText(parent, size, justify, flags) return ns.CreateText(parent, size, justify, flags) end
-- font file for a role: "body" or "display" (Cinzel headings)
function API.Font(role) return ns.FontFor(role or "body") end
-- colours as { r, g, b }; panel = the window background { r, g, b, a } (pass it to UI.Box)
function API.Colors()
    local UI = ns.UI
    return { accent = UI.ACCENT, text = UI.TEXT, muted = UI.MUTED, heading = UI.HEADING,
        panel = ns.STYLE and ns.STYLE.panelColor }
end

-- Registration ------------------------------------------------------------------------------------

-- one frame after login: mUI's modules build their frames at login too (after the base)
local function RunInit(plugin)
    if not plugin.init or plugin.started then return end
    if plugin.kind == "skin" and not SkinEnabled(plugin) then return end
    plugin.started = true
    ns.After("Timer Plugins.lua:92", 0, function()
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
        kind = KINDS[def.kind] and def.kind or "module",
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
            author = plugin.author, version = plugin.version }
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

ns:On("PLAYER_LOGIN", "Plugins.lua:173", function()
    loggedIn = true
    for _, plugin in ipairs(order) do RunInit(plugin) end
end)
