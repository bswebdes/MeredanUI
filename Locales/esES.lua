-- Spanish (Spain and Latin America) (esES). Missing texts show in English.
local _, ns = ...
if ns.LOCALE ~= "esES" and ns.LOCALE ~= "esMX" then return end
local L = ns.L -- luacheck: ignore 211 (filled in later)

-- Spain writes decimals with a comma; this file also runs for esMX, and Mexico uses a point
if ns.LOCALE == "esES" then L["DECIMAL_SEPARATOR"] = "," end

