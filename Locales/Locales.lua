-- Translations. English is the default: the key itself is the English text, so a missing
-- translation shows English. Each language has its own file next to this one (deDE.lua, ...)
-- that only fills in its texts when that language is active.
local _, ns = ...

-- Active language: the client's, or a local developer override (/mui lang <code>, stored by the
-- DevLog addon, which loads before mUI and is never part of a release).
local locale = GetLocale()
if locale == "enGB" then locale = "enUS" end
local override = DevLogDB and DevLogDB.muiLocale
if type(override) == "string" and override ~= "" then locale = override end
ns.LOCALE = locale
-- Texts that must match the game client itself (channel names ...) use the real client language
ns.CLIENT_LOCALE = GetLocale()

local L = setmetatable({}, { __index = function(_, key) return key end })
ns.L = L

-- Keys that are not English text themselves
L["DECIMAL_SEPARATOR"] = "."
L["DM_CURRENT_SHORT"] = "C"
L["DM_OVERALL_SHORT"] = "O"
L["MOVER_bar1"] = "Main bar"
L["MOVER_bar2"] = "Bar 2 (Shift)"
L["MOVER_bar3"] = "Bar 3 (Alt)"
L["MOVER_bar4"] = "Bar 4"
L["MOVER_bar5"] = "Bar 5"
L["MOVER_bar6"] = "Bar 6 (right)"
L["MOVER_bar7"] = "Bar 7 (bottom left)"
L["MOVER_bar8"] = "Bar 8 (bottom right)"
L["MOVER_petbar"] = "Pet bar"
L["MOVER_stancebar"] = "Stance bar"
