---@meta
-- Type definitions for MeredanUI's plugin API (MeredanUI_API), for the Lua language server (LuaLS / the
-- VS Code Lua extension) and AI coding tools: autocompletion, argument hints and checks.
-- Not loaded by the game. Copy this file into your plugin's folder (or add the folder it is in to your
-- workspace library) and don't list it in your TOC. Guide: docs/MODULES.md. API version 4.

---@class MeredanUIColor
---@field [1] number red 0-1
---@field [2] number green 0-1
---@field [3] number blue 0-1
---@field [4]? number alpha 0-1 (panel only)

---@class MeredanUIColors
---@field accent MeredanUIColor Surf Green, mUI's highlight colour
---@field text MeredanUIColor normal text
---@field muted MeredanUIColor grey text
---@field heading MeredanUIColor headings
---@field panel MeredanUIColor window background { r, g, b, a } - pass it to UI.Box
---@field frameLine MeredanUIColor (API 3) thin lines and dividers in the frame material
---@field itemEdge MeredanUIColor (API 3) edge of item frames
---@field field MeredanUIColor (API 4) fill of buttons and inputs
---@field hover MeredanUIColor (API 4) that fill on hover

---@class MeredanUIPage
local MeredanUIPage = {}
---@param title string
---@param subtitle? string
function MeredanUIPage:AddTitle(title, subtitle) end
---@param text string
function MeredanUIPage:AddHeader(text) end
---@param text string
function MeredanUIPage:AddNote(text) end
---@param label string
---@param get fun(): boolean
---@param set fun(value: boolean)
---@param opts? { help?: string, reload?: boolean }
function MeredanUIPage:AddCheckbox(label, get, set, opts) end
---@param label string
---@param min number
---@param max number
---@param step number
---@param get fun(): number
---@param set fun(value: number)
---@param format? string|fun(value: number): string
---@param default? number
---@param opts? { help?: string, reload?: boolean }
function MeredanUIPage:AddSlider(label, min, max, step, get, set, format, default, opts) end
---@param label string
---@param items fun(): { value: any, label: string }[]
---@param get fun(): any
---@param set fun(value: any)
---@param opts? { help?: string, reload?: boolean }
function MeredanUIPage:AddDropdown(label, items, get, set, opts) end
---@param label string
---@param get fun(): string
---@param set fun(value: string)
---@param maxLetters? integer
function MeredanUIPage:AddTextField(label, get, set, maxLetters) end
---@param label string
---@param onClick fun()
function MeredanUIPage:AddButton(label, onClick) end

---@class MeredanUIPluginDef
---@field name string unique, must not start with "MeredanUI"
---@field title? string shown in /mui under Plugins
---@field apiVersion? integer the API version you need (default 1); too new = the plugin stays off with a chat note
---@field kind? "module"|"integration"|"skin"|"theme"
---@field addon? string your addon folder: author and version come from its TOC
---@field author? string
---@field version? string
---@field defaults? table settings per mUI profile (read them with GetSettings)
---@field init? fun(api: MeredanUI_API) after login and mUI's modules, out of combat
---@field build? fun(page: MeredanUIPage, api: MeredanUI_API) your page under Plugins in /mui (not for skins)

---@class MeredanUIToastDef
---@field title string
---@field text? string
---@field icon? number|string texture
---@field color? MeredanUIColor
---@field quality? integer item quality colour
---@field key? any same key again updates the toast
---@field sticky? boolean stays until clicked
---@field tooltip? fun(tooltip: GameTooltip)
---@field onClick? fun()

---@class MeredanUIToastHandle
---@field kind "roll"|"other" "roll" for roll results
---@field title string?
---@field seen boolean the mouse was over it
---@field frame Frame look, don't rebuild
---@field StartTimer fun(self: MeredanUIToastHandle) start its close countdown now

---@class MeredanUIInfoBarFieldDef
---@field key string
---@field label? string name in the settings
---@field icon? number|string texture
---@field text fun(): string|number
---@field tooltip? fun(tooltip: GameTooltip)
---@field onClick? fun(button: Button, mouseButton: string)
---@field live? boolean read every second
---@field enabled? boolean on until the player switches it off

---@class MeredanUITooltipLines
---@field AddLine fun(self: MeredanUITooltipLines, text: string, r?: number, g?: number, b?: number, wrap?: boolean)
---@field AddDoubleLine fun(self: MeredanUITooltipLines, left: string, right: string, lr?: number, lg?: number, lb?: number, rr?: number, rg?: number, rb?: number)

---@class MeredanUIBagItem
---@field itemID integer
---@field link string?
---@field quality integer?
---@field count integer
---@field bag integer? nil in the guild bank
---@field slot integer? nil in the guild bank
---@field where? "bags"|"bank"|"guildbank" (API 3, item button decorations)

---@class MeredanUIBagBadge
---@field text? string
---@field color? MeredanUIColor
---@field icon? number|string
---@field position? "TOP"|"CENTER"|"LEFT"|"RIGHT"|"BOTTOM"|"TOPLEFT"|"TOPRIGHT"|"BOTTOMLEFT"|"BOTTOMRIGHT" default TOP; mUI's own marks sit in the corners

---@class MeredanUIMapPinDef
---@field key any same key again moves or changes the pin
---@field mapID integer
---@field x number 0-1
---@field y number 0-1
---@field icon? number|string
---@field size? number
---@field group? any for RemoveMapPins
---@field tooltip? fun(tooltip: GameTooltip)
---@field onClick? fun(pin: Frame, mouseButton: string)

---@class MeredanUINameplateInfo
---@field friendly boolean the plate shows a friendly unit
---@field forces boolean the Mythic+ forces text below the bar is shown ("BELOW" shares its row)
---@field health StatusBar the plate's health bar

---@class MeredanUINameplateWidgetDef
---@field key string
---@field position? "BELOW"|"LEFT"|"RIGHT"
---@field create? fun(widget: Frame) once per plate
---@field update fun(widget: Frame, unit: string, info: MeredanUINameplateInfo) when a plate shows a unit (info: API 3)

---@class MeredanUIMerchantItem
---@field index integer merchant index (GetMerchantItemInfo, BuyMerchantItem)
---@field link string?
---@field name string
---@field price integer?
---@field count integer?
---@field quality integer?
---@field usable boolean?

---@class MeredanUIMerchantFilterDef
---@field key string
---@field filter? fun(item: MeredanUIMerchantItem): boolean? false hides the item
---@field sort? fun(a: MeredanUIMerchantItem, b: MeredanUIMerchantItem): boolean the first plugin with a sort wins
---@field bar? fun(parent: Frame): number build a bar once, return its height
---@field showBar? fun(): boolean the bar shows under the search box while true
---@field line? fun(item: MeredanUIMerchantItem): string? (API 5) text for the grey line under the name

---@class MeredanUITalent
---@field entryID integer
---@field rank integer learned rank, 0 = no point
---@field maxRanks integer
---@field nextEntryID integer? nil at max rank
---@field nextRank integer? nil at max rank

---@class MeredanUI_UI
---@field Text fun(parent: Frame, size: number, justify?: string, color?: MeredanUIColor): FontString
---@field Button fun(parent: Frame, label: string, onClick: fun(), width?: number): Button
---@field IconButton fun(parent: Frame, iconName: string, onClick: fun(), size?: number): Button
---@field Icon fun(parent: Frame, iconName: string, size?: number, color?: MeredanUIColor): Texture
---@field Box fun(frame: Frame, color: MeredanUIColor, noBorder?: boolean) noBorder = true: background only
---@field AddClearButton fun(editBox: EditBox, onClear?: fun())
---@field Title fun(parent: Frame, size?: number, justify?: string): FontString (API 4)
---@field EditBox fun(parent: Frame, height?: number): EditBox (API 4)
---@field ArrowButton fun(parent: Frame, direction: "left"|"right", onClick: fun(), size?: number): Button (API 4)
---@field LabelCheck fun(parent: Frame, label: string, onClick?: fun(button: Button, checked: boolean)): Button (API 4) button:SetChecked(on), button:GetChecked()
---@field OpenList fun(owner: Frame, items: { value: any, label: string, icon?: string, color?: MeredanUIColor, separator?: boolean }[], selected: any, onSelect: fun(value: any), opts?: { menu?: boolean, title?: string }) (API 4)
---@field CloseList fun() (API 4)
---@field ScrollArea fun(parent: Frame): Frame (API 4) area.child holds the content; area:SetContentHeight(h)
---@field Card fun(frame: Frame) (API 4)
---@field CardTint fun(card: Frame): Texture (API 4)
---@field CardTintState fun(tint: Texture, selected?: boolean, hover?: boolean) (API 4)
---@field ShowHelp fun(owner: Frame, text: string) (API 4)
---@field HideHelp fun() (API 4)

---@class MeredanUI_API
---@field VERSION integer API version of the installed mUI; only grows
---@field UI MeredanUI_UI
---@field ACTION_BUTTON_PREFIX string (API 3) "MeredanUIBar": names are prefix .. bar .. "Button" .. slot
MeredanUI_API = {}

---@param def MeredanUIPluginDef
function MeredanUI_API.RegisterPlugin(def) end
---Your settings in the active mUI profile, defaults filled in. Read them from init on.
---@param name string
---@return table?
function MeredanUI_API.GetSettings(name) end
---Is one of mUI's modules running? area = folder name after "MeredanUI_" ("Bags", "Map", ...).
---@param area string
---@return boolean
function MeredanUI_API.IsModuleLoaded(area) end
---Run fn now or right after combat.
---@param fn fun()
function MeredanUI_API.AfterCombat(fn) end

---(API 2) Take over the description in mUI's talent tooltips; nil removes it. Return true when you added it.
---@param fn? fun(tooltip: GameTooltip, talent: MeredanUITalent): boolean?
function MeredanUI_API.SetTalentTooltipHandler(fn) end
---(API 2) A toast in mUI's look; false while mUI's toasts are off.
---@param def MeredanUIToastDef
---@return boolean
function MeredanUI_API.ShowToast(def) end
---(API 2)
---@param key any
function MeredanUI_API.HideToast(key) end
---(API 2)
---@param key any
---@return boolean
function MeredanUI_API.IsToastShown(key) end
---(API 2) A field in mUI's info bar; the player switches it on in the settings.
---@param def MeredanUIInfoBarFieldDef
function MeredanUI_API.AddInfoBarField(def) end
---(API 2) Redraw the info bar after your field's text changed.
function MeredanUI_API.UpdateInfoBar() end
---(API 2) Lines in mUI's block on item tooltips.
---@param fn fun(lines: MeredanUITooltipLines, item: { itemID: integer, link: string? })
function MeredanUI_API.AddItemTooltipLines(fn) end
---(API 2) A badge on the slots of mUI's bag, bank and guild bank windows.
---@param fn fun(item: MeredanUIBagItem): MeredanUIBagBadge?
function MeredanUI_API.AddBagBadge(fn) end
---(API 2) Redraw the bag badges after your data changed.
function MeredanUI_API.RefreshBagBadges() end
---(API 2) "StyleChanged" fn(), "LayoutChanged" fn(layoutID), (API 3) "ToastShown" fn(toast).
---@param event "StyleChanged"|"LayoutChanged"|"ToastShown"
---@param fn fun(...)
function MeredanUI_API.On(event, fn) end
---(API 2) Adds /mui name.
---@param name string one word
---@param help string
---@param fn fun(rest: string)
function MeredanUI_API.AddCommand(name, help, fn) end
---(API 2) A pin on mUI's map, or change the pin with this key.
---@param def MeredanUIMapPinDef
function MeredanUI_API.AddMapPin(def) end
---(API 2)
---@param key any
function MeredanUI_API.RemoveMapPin(key) end
---(API 2)
---@param group any
function MeredanUI_API.RemoveMapPins(group) end
---(API 2) An own display on mUI's nameplates.
---@param def MeredanUINameplateWidgetDef
function MeredanUI_API.AddNameplateWidget(def) end
---(API 2) Run every widget's update again on the plates shown now.
function MeredanUI_API.UpdateNameplateWidgets() end

---The deep mUI window frame around a frame (the material the player chose).
---@param frame Frame
---@param opts? { small?: boolean, target?: Region } target = the visible area to frame (default: frame)
function MeredanUI_API.RuneFrame(frame, opts) end
---A font string in mUI's font.
---@param parent Frame
---@param size number
---@param justify? string
---@param flags? string
---@return FontString
function MeredanUI_API.CreateText(parent, size, justify, flags) end
---Font file for a role.
---@param role? "body"|"display"
---@return string
function MeredanUI_API.Font(role) end
---@return MeredanUIColors
function MeredanUI_API.Colors() end

---(API 3) Rounds a size to whole screen pixels (at least one).
---@param value number
---@return number
function MeredanUI_API.Snap(value) end
---(API 3) One screen pixel in UI units.
---@return number
function MeredanUI_API.PixelSize() end
---(API 3) mUI's 1 px border; inside = drawn within the frame. Returns the four edge textures.
---@param frame Frame
---@param inside? boolean
---@param thickness? integer pixels
---@return Texture[]
function MeredanUI_API.AddBorder(frame, inside, thickness) end
---(API 3) One of mUI's flat icons by name ("Close", "Check", ...) on a texture.
---@param texture Texture
---@param name string
function MeredanUI_API.SetIcon(texture, name) end
---(API 3) The same icon as |T...|t markup for text.
---@param name string
---@param size number
---@param color? MeredanUIColor
---@param yOffset? number
---@return string
function MeredanUI_API.IconMarkup(name, size, color, yOffset) end
---(API 3) true when the player uses mUI's 3D icon set (icon names with "3D" at the end).
---@return boolean
function MeredanUI_API.Icons3D() end
---(API 3) How far RuneFrame's frame reaches beyond a window.
---@return number
function MeredanUI_API.WindowFrameReach() end

---(API 3) Like hooksecurefunc: Hook(table, "Method", fn) or Hook("GlobalFunction", fn); errors as one chat note
---naming your plugin, and in the error log of mUI's Developer tools.
---@param target table|string
---@param method string|function
---@param fn? function
function MeredanUI_API.Hook(target, method, fn) end
---(API 3) Like frame:HookScript, errors reported like Hook.
---@param frame Frame
---@param script string
---@param fn function
function MeredanUI_API.HookScript(frame, script, fn) end
---(API 3) Like C_Timer.After, errors reported like Hook.
---@param seconds number
---@param fn fun()
function MeredanUI_API.After(seconds, fn) end
---(API 3) A Blizzard setting only while you need it; nil gives the player's own value back.
---@param name string
---@param value? string|number|boolean
function MeredanUI_API.SetTemporaryCVar(name, value) end
---(API 3) fn(button, item) for every slot of the bag, bank and guild bank windows each time mUI draws it;
---item is nil for an empty slot. The item table is reused: read it, don't keep it.
---@param fn fun(button: Button, item: MeredanUIBagItem?)
function MeredanUI_API.AddItemButtonDecoration(fn) end
---(API 3) Draw the slots again (also redraws the bag badges).
function MeredanUI_API.RefreshItemButtons() end
---(API 3) Filter, sort and an own bar on the shop page of mUI's merchant window.
---@param def MeredanUIMerchantFilterDef
function MeredanUI_API.AddMerchantFilter(def) end
---(API 3) Apply the merchant filters again.
function MeredanUI_API.RefreshMerchant() end
---(API 3) mUI's unit frame: "player", "target", "targettarget", "pet", "focus", "boss1".."boss5",
---"arena1".."arena5". Hang own parts on it; don't move or resize it.
---@param unit string
---@return Frame?
function MeredanUI_API.GetUnitFrame(unit) end
---(API 3) mUI's action buttons in bar order.
---@return Button[]
function MeredanUI_API.GetActionButtons() end
---(API 3) The frame mUI's chat sits in; nil while the chat module is off.
---@return Frame?
function MeredanUI_API.GetChatAnchor() end
