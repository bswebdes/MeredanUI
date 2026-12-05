-- Public API for other addons ("plugins"): MeredanUI_API. mUI's own modules share the internal
-- namespace; plugins get only this narrow, versioned table (ElvUI's lesson: handing out the whole
-- engine makes every internal a public API). Guide with an example: docs/MODULES.md.
--
--   local mUI = MeredanUI_API
--   mUI.RegisterPlugin({ name = "MyPlugin", title = "My plugin", apiVersion = 1,
--       defaults = { enabled = true },          -- per mUI profile, see GetSettings
--       init = function(api) ... end,           -- after login and mUI's modules, out of combat
--       build = function(page, api) ... end })  -- own page under "Plugins" in /mui
--
-- API.VERSION only grows; a plugin that asks for more than this mUI has gets a chat note and stays off.
local _, ns = ...
local L = ns.L

local API = { VERSION = 1 }
_G.MeredanUI_API = API

local plugins, order = {}, {}
local loggedIn = false

local function Report(name, err)
    ns.Print(L["Plugin %s: %s"], name, tostring(err))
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
    plugin.started = true
    C_Timer.After(0, function()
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
    local plugin = { name = def.name, title = def.title or def.name, defaults = def.defaults,
        init = type(def.init) == "function" and def.init or nil,
        build = type(def.build) == "function" and def.build or nil }
    plugins[def.name] = plugin
    order[#order + 1] = plugin
    if loggedIn then RunInit(plugin) end -- registered late (load on demand): start right away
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

ns:On("PLAYER_LOGIN", function()
    loggedIn = true
    for _, plugin in ipairs(order) do RunInit(plugin) end
end)
