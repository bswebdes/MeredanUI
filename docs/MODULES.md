# Write your own mUI module

MeredanUI is a small base addon plus modules. Each module is its own addon folder with its own checkbox in the addon list. A plugin gets its own page in the mUI settings and uses the mUI look.

If you'd like a feature that mUI doesn't have, you don't have to wait for me. You can build it as a plugin of your own and publish it on CurseForge or Wago.

## The quick start

Copy the example from [`docs/example/mUI_Example`](example/mUI_Example), rename the folder, the TOC and the name inside the Lua file. Then load the game. Your page shows up in `/mui` under **Plugins**.

## The TOC

```
## Interface: 16001
## Title: My Plugin
## Dependencies: MeredanUI
## AllowLoadGameType: camelot
## Group: MeredanUI
```

- `Dependencies: MeredanUI` makes sure the game loads mUI first and doesn't load your plugin without it. On CurseForge, add MeredanUI as a required dependency, so the app installs it along with yours.
- `Group: MeredanUI` lists your plugin under mUI in the addon list. Leave it out if you'd rather be on your own line.
- Please don't start your folder or plugin name with `MeredanUI`. mUI treats those as its own modules.

## Registering

Everything goes through the global `MeredanUI_API`.

```lua
local mUI = MeredanUI_API
if not mUI then return end

mUI.RegisterPlugin({
    name = "MyPlugin",            -- unique, your folder name is a good choice
    title = "My plugin",          -- shown in the settings
    apiVersion = 1,               -- the API version you wrote against
    kind = "module",              -- "module", "integration", "skin" or "theme"
    addon = "MyPlugin",           -- your addon folder, author and version are read from its TOC
    defaults = { enabled = true },
    init = function(api) end,     -- after login and mUI's modules, out of combat
    build = function(page, api) end, -- your settings page
})
```

## Kinds

`kind` tells mUI what your plugin is. It decides where it shows up in the settings window.

| Kind | What it is | In the settings |
|---|---|---|
| `module` (default) | a feature of its own | own page under Plugins |
| `integration` | connects another addon to mUI | own page under Plugins |
| `skin` | only changes how something looks | a checkbox on mUI's Skins page, no page of its own |
| `theme` | colours and materials for mUI | own page under Plugins |

A `skin` that the player switched off is not started: mUI skips its `init` (the change takes effect after a reload). Every plugin is listed under Modules › Overview with its kind, author and version. Author and version come from the `## Author` and `## Version` lines of your TOC; `author` and `version` in the table override them.

Register while your files load, as in the example. A plugin that registers after the settings window was opened still starts, but its page appears after the next reload.

Errors in `init`, `build` and on your settings page are caught and reported in the chat. They don't stop mUI or other plugins.

## Settings

`api.GetSettings(name)` returns your settings table in the player's current mUI profile, with your `defaults` filled in (nested tables too). Profiles in mUI cover your plugin as well. Read your settings from `init` on, because before login the profile can still be a placeholder. Switching profiles reloads the UI, so you don't need to watch for it.

## The settings page

`build(page, api)` gets an empty page. These are the building blocks.

| Call | What it adds |
|---|---|
| `page:AddTitle(title, subtitle)` | page title |
| `page:AddHeader(text)` | section heading |
| `page:AddNote(text)` | a short line of text |
| `page:AddCheckbox(label, get, set, opts)` | checkbox |
| `page:AddSlider(label, min, max, step, get, set, format, default, opts)` | slider |
| `page:AddDropdown(label, items, get, set, opts)` | dropdown, `items` returns `{ { value = ..., label = ... } }` |
| `page:AddTextField(label, get, set, maxLetters)` | text input |
| `page:AddButton(label, onClick)` | button |

`get` returns the current value, `set(value)` stores it. Checkbox, slider and dropdown take an optional last argument `opts`, for example `{ help = "Tooltip text" }` or `{ reload = true }` for settings that need a reload.

## The mUI look

| Call | What it does |
|---|---|
| `api.UI.Box(frame, api.Colors().panel, true)` | the mUI window background behind a frame |
| `api.RuneFrame(frame)` | the deep mUI window frame, in the material the player chose |
| `api.CreateText(parent, size, justify, flags)` | text in the mUI font |
| `api.UI.Text(parent, size, justify, color)` | text with a colour |
| `api.UI.Button(parent, label, onClick, width)` | mUI button |
| `api.UI.IconButton(parent, icon, onClick, size)` | icon button (mUI icon names like `"Close"` or `"Edit"`) |
| `api.UI.AddClearButton(editBox, onClear)` | the X that clears a search box |
| `api.UI.Title(parent, size, justify)` (API 4) | a heading in mUI's heading font |
| `api.UI.EditBox(parent, height)` (API 4) | a flat input; focus shows the accent border |
| `api.UI.ArrowButton(parent, "left" or "right", onClick, size)` (API 4) | arrow button for paging, greyed out while disabled |
| `api.UI.LabelCheck(parent, label, onClick)` (API 4) | checkbox with text; `onClick(button, checked)`, `button:SetChecked(on)`, `button:GetChecked()` |
| `api.UI.OpenList(owner, items, selected, onSelect, opts)` (API 4) | mUI's dropdown list below `owner`; `items = { { value, label, icon, color, separator } }`, `onSelect(value)`; `opts.menu = true` opens it at the cursor as a context menu, `opts.title` adds a heading. A second call on the same owner closes it |
| `api.UI.CloseList()` (API 4) | closes that list |
| `api.UI.ScrollArea(parent)` (API 4) | area with mouse wheel and mUI's scrollbar: build into `area.child`, then `area:SetContentHeight(h)`. With an edit box inside, call `SetContentHeight`/`ScrollTo` one frame later (e.g. from `OnSizeChanged`), or the box stays blank |
| `api.UI.Card(frame)` (API 4) | a list entry plate (like the merchant's item cards) |
| `api.UI.CardTint(card)`, `api.UI.CardTintState(tint, selected, hover)` (API 4) | the light tint over a card for hover and selection |
| `api.UI.ShowHelp(owner, text)`, `api.UI.HideHelp()` (API 4) | mUI's help tooltip (the "i" in the settings) |
| `api.Font(role)` | font file, `"body"` or `"display"` |
| `api.Colors()` | `accent`, `text`, `muted`, `heading` as `{ r, g, b }`, `panel` (the window background) as `{ r, g, b, a }`; from API 3 also `frameLine` (dividers in the frame material) and `itemEdge` (edge of item frames); from API 4 `field` (fill of buttons and inputs) and `hover` |
| `api.Snap(value)` (API 3) | rounds a size to whole screen pixels, at least one: use it for lines and borders |
| `api.PixelSize()` (API 3) | one screen pixel in UI units |
| `api.AddBorder(frame, inside, thickness)` (API 3) | mUI's 1 px border; `inside` draws it within the frame (clipped lists keep it); returns the four edges |
| `api.SetIcon(texture, name)` (API 3) | puts one of mUI's flat icons (`"Close"`, `"Check"` …) on a texture; recolour with `SetVertexColor` |
| `api.IconMarkup(name, size, color, yOffset)` (API 3) | the same icon as `|T…|t` markup inside text |
| `api.Icons3D()` (API 3) | `true` when the player uses mUI's 3D icon set: then use the names with `3D` at the end, they keep their own colours |
| `api.WindowFrameReach()` (API 3) | how far `RuneFrame` reaches beyond a window: room to keep to the screen edge and to neighbours |

## Other helpers

- `api.IsModuleLoaded(area)` tells you whether one of mUI's modules runs. The area is the folder name after `MeredanUI_`, for example `"Bags"` or `"Map"`. Ask from `init` on, as modules may load after your files.
- `api.AfterCombat(fn)` runs `fn` now or right after combat. Use it for anything that touches protected frames.
- `api.SetTalentTooltipHandler(fn)` lets your plugin write the description in mUI's talent tooltips (class talents and legacy). Needs `apiVersion = 2`. Pass `nil` to remove it; only one plugin can hold it.

```lua
api.SetTalentTooltipHandler(function(tooltip, talent)
    -- talent = { entryID, rank, maxRanks, nextEntryID, nextRank }
    -- rank is the learned rank (0 when no point is spent)
    -- nextEntryID and nextRank are nil at max rank (legacy talents can use another entry for the next rank)
    tooltip:AppendInfo("GetTraitEntry", talent.entryID, math.max(talent.rank, 1))
    return true -- you added the description: mUI skips its own and the "Next rank:" block
end)
```

  Return `false` (or nothing) to keep mUI's text. If your handler raises an error, mUI shows its own text and prints the error once.
- `api.Hook(target, "Method", fn)`, `api.Hook("GlobalFunction", fn)`, `api.HookScript(frame, "OnShow", fn)` and `api.After(seconds, fn)` (API 3) work like `hooksecurefunc`, `HookScript` and `C_Timer.After`, but an error in `fn` comes as one chat note with your plugin's name instead of a Lua error on every call.
- `api.SetTemporaryCVar(name, value)` (API 3) sets a Blizzard setting only while you need it; `nil` gives the player's own value back.
- `api.GetUnitFrame(unit)` (API 3) is mUI's frame for `"player"`, `"target"`, `"targettarget"`, `"pet"`, `"focus"`, `"boss1"`–`"boss5"` or `"arena1"`–`"arena5"` (nil while the module is off). Hang your own parts on it; don't move or resize it.
- `api.GetActionButtons()` (API 3) lists mUI's action buttons (LibActionButton) in bar order. Their names are `api.ACTION_BUTTON_PREFIX .. bar .. "Button" .. slot`, e.g. `MeredanUIBar1Button1` – what bar addons ask for.
- `api.GetChatAnchor()` (API 3) is the frame mUI's chat sits in (position and size), nil while the chat module is off.
- `api.VERSION` is the API version of the installed mUI. It only grows, so code written for version 1 keeps working.

## Item buttons (API 3)

`api.AddItemButtonDecoration(fn)` runs `fn(button, item)` for every slot of mUI's bag, bank and guild bank windows each time mUI draws it, after mUI's own marks. `item = { itemID, link, quality, count, bag, slot, where }` (`where` = `"bags"`, `"bank"` or `"guildbank"`), or `nil` for an empty slot – hide your parts then. The table is reused: read it, don't keep it. Hang your parts on the button once; the button stays mUI's. `api.RefreshItemButtons()` draws the slots again after your data changed. For a simple corner mark, `api.AddBagBadge` (below) is enough.

```lua
api.AddItemButtonDecoration(function(button, item)
    if not button.myLine then
        button.myLine = button:CreateTexture(nil, "OVERLAY")
        button.myLine:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -1)
        button.myLine:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -1)
        button.myLine:SetHeight(api.Snap(2))
    end
    local color = item and MyAddon.ColorFor(item.itemID)
    button.myLine:SetShown(color ~= nil)
    if color then button.myLine:SetColorTexture(color[1], color[2], color[3]) end
end)
```

## Merchant window (API 3)

`api.AddMerchantFilter({ key, filter, sort, bar, showBar })` works on the shop page of mUI's merchant window:

- `filter(item)` returns `false` to hide an item. `item = { index, link, name, price, count, quality, usable }`; `index` is the merchant index (`GetMerchantItemInfo`, `BuyMerchantItem`).
- `sort(a, b)` returns `true` when `a` comes first. The first plugin with a sort wins.
- `bar(parent)` builds an own bar once in `parent` and returns its height; it sits under the search box while `showBar()` returns true.
- `line(item)` (API 5) returns text for the grey line under the item's name, after mUI's own parts (`nil` adds nothing). Needs `apiVersion = 5`.

Cards, buying and tooltips stay mUI's. `api.RefreshMerchant()` applies your filter again after your choices changed.

## Toasts

`api.ShowToast(def)` shows a toast in mUI's look, like the loot and trainer toasts. Needs `apiVersion = 2`.

```lua
api.ShowToast({
    title = "My plugin",                -- small line on top
    text = "Something happened",        -- the main line
    icon = 134400,                      -- texture (file ID or path)
    color = { 0.56, 0.8, 0.71 },        -- text colour, or quality = an item quality
    key = "ready",                      -- optional: a toast with the same key updates the first one
    sticky = true,                      -- optional: stays until the player closes it
    tooltip = function(tooltip) tooltip:AddLine("More details") end, -- optional
    onClick = function() print("clicked") end,                        -- optional
})
```

It returns `false` when the player switched mUI's toasts off, so you can show your own message instead. `api.HideToast(key)` takes a toast away, `api.IsToastShown(key)` tells you whether it's still there. Keys are your own: they never collide with mUI's toasts.

## Info bar

`api.AddInfoBarField(def)` adds a field to mUI's info bar at the bottom of the screen. Needs `apiVersion = 2`.

```lua
api.AddInfoBarField({
    key = "session",                     -- unique within your plugin
    label = "Session time",              -- name in the settings
    icon = 134400,                       -- optional texture
    text = function() return "12 min" end,
    tooltip = function(tooltip) tooltip:AddLine("Played this session") end, -- optional
    onClick = function(button, mouseButton) end,                             -- optional
    live = true,                         -- optional: read the text every second
    enabled = false,                     -- optional: true = on until the player switches it off
})
```

The player switches the field on under Settings › Minimap & info bar › Info bar. Without `live`, call `api.UpdateInfoBar()` when your text changes. Registering the same key again replaces the field.

The info bar also lists every LibDataBroker data source, so addons with a broker display (as used by Titan Panel or ChocolateBar) can show up there without being an mUI plugin.

## Item tooltips

`api.AddItemTooltipLines(fn)` adds your lines to mUI's block on item tooltips, after mUI's own lines. Needs `apiVersion = 2`.

```lua
api.AddItemTooltipLines(function(lines, item)
    -- item = { itemID, link }; link can be nil
    if item.itemID == 6948 then
        lines:AddLine("Takes you home", 0.8, 0.8, 0.8)
        lines:AddDoubleLine("Uses", "12", 1, 1, 1, 1, 0.82, 0)
    end
end)
```

It runs while mUI's tooltip module is on (`api.IsModuleLoaded("Tooltip")`) and only on the main tooltips, not on the comparison tooltips.

## Bag slots

`api.AddBagBadge(fn)` puts a small badge on the slots of mUI's bag, bank and guild bank windows. Needs `apiVersion = 2`.

```lua
api.AddBagBadge(function(item)
    -- item = { itemID, link, quality, count, bag, slot }; no bag and slot in the guild bank
    -- the table is reused for every slot: read it, don't keep it
    if item.quality == 0 then
        return { text = "J", color = { 0.6, 0.6, 0.6 }, position = "TOP" }
    end
end)
```

Return `nil` for no badge, or `{ text, color, icon, position }` with a text or an icon. `position` is `"TOP"` (the default), `"CENTER"`, `"LEFT"`, `"RIGHT"`, `"BOTTOM"` or a corner. mUI's own marks sit in the corners: the upgrade arrow top left, "BoE" top right, the item level bottom left and the stack count bottom right. Call `api.RefreshBagBadges()` when your badges change. The slot buttons themselves stay mUI's, so a plugin can't break them in combat.

## Events

`api.On(event, fn)` calls `fn` when something in mUI changes while playing. Needs `apiVersion = 2`.

| Event | When | `fn` gets |
|---|---|---|
| `"StyleChanged"` | the theme, the background opacity or the font changed | nothing |
| `"LayoutChanged"` | the screen layout or the screen size changed and mUI placed its frames again (out of combat; in combat it comes once combat ends) | the layout ID |
| `"ToastShown"` (API 3) | a toast just showed | `toast`: `kind` (`"roll"` for roll results, else `"other"`), `title`, `seen` (the mouse was over it), `toast:StartTimer()` starts its close countdown now, `frame` (look, don't rebuild) |

```lua
api.On("StyleChanged", function()
    box.text:SetTextColor(unpack(api.Colors().heading)) -- follow mUI's new colours
end)
```

Switching the mUI profile or the frame material always reloads the UI, so there is no event for them: read your settings and colours in `init`.

## Commands

`api.AddCommand(name, help, fn)` adds `/mui name`. Needs `apiVersion = 2`.

```lua
api.AddCommand("example", "Show the example box", function(rest)
    -- rest is the text after the command, e.g. "on" for /mui example on
    box:Show()
end)
```

`help` shows in `/mui help`. The name is one word. Names mUI uses itself, or that another plugin took first, are refused with a note in the chat.

## Map pins

`api.AddMapPin(def)` puts a marker on mUI's map window. Needs `apiVersion = 2`.

```lua
api.AddMapPin({
    key = "camp",                  -- your name for this pin; the same key again moves or changes it
    mapID = 1429,                  -- the map it shows on (C_Map map ID)
    x = 0.42, y = 0.65,            -- position on that map, 0 to 1
    icon = 134400,                 -- texture
    size = 20,                     -- optional, in pixels
    group = "camps",               -- optional: remove a whole group at once
    tooltip = function(tooltip) tooltip:AddLine("Camp") end,    -- optional
    onClick = function(pin, mouseButton) end,                   -- optional
})
```

`api.RemoveMapPin(key)` takes one pin away, `api.RemoveMapPins(group)` a whole group. A pin shows on its own map only, not on the zone or continent above it. Without `onClick`, a right-click on the pin goes up one map, like on mUI's own pins. Pins show while mUI's map module runs (`api.IsModuleLoaded("Map")`). Addons that draw through the HereBeDragons-Pins library show on mUI's map too.

## Nameplate widgets

`api.AddNameplateWidget(def)` adds your own display to mUI's nameplates. Needs `apiVersion = 2`.

```lua
api.AddNameplateWidget({
    key = "target",
    position = "BELOW",            -- "BELOW" (under the cast bar, default), "LEFT" or "RIGHT"
    create = function(widget)      -- once per plate: build your parts in the empty frame
        widget.text = api.CreateText(widget, 10, "CENTER")
        widget.text:SetPoint("TOP")
    end,
    update = function(widget, unit, info) -- whenever a plate shows up, and on UpdateNameplateWidgets
        if not UnitCanAttack("player", unit) then return widget:Hide() end
        local name = UnitName(unit .. "target")
        if issecretvalue(name) or name == nil then return widget:Hide() end -- issecretvalue first: even == nil fails on a secret
        widget.text:SetText(name)
    end,
})
```

mUI gives each plate an empty frame per widget (`widget`). Plates are reused, so `create` runs once per plate and `update` every time the plate shows a new unit. Call `api.UpdateNameplateWidgets()` from your own events (for example `UNIT_TARGET`) to run `update` again on all plates shown now. Hide the widget in `update` where it doesn't fit. WoW Forever hides some unit values from addons: check `issecretvalue(v)` before you compare, calculate or show anything that comes from a unit. Widgets show while mUI's nameplate module runs (`api.IsModuleLoaded("Nameplates")`).

From API 3 `update` also gets `info = { friendly, forces, health }`: `friendly` is true on a friendly plate, `forces` is true while the Mythic+ forces text shows below the bar (`"BELOW"` shares its row), `health` is the plate's health bar if you want to anchor to it. The table is reused: read it, don't keep it.

## Errors in your functions

mUI calls the functions you hand to these helpers on its own (tooltips, slots, info bar). If one of them raises an error, mUI prints it once in the chat and goes on without your part.

## Good to know

- WoW Forever hides some combat values from addons (secret values). Check with `issecretvalue(v)` before you compare or calculate anything that comes from units or combat.
- Don't change Blizzard frames or action bars in combat. `api.AfterCombat` helps.
- If something in this API is missing for your plugin, open an issue on GitHub and describe what you're building.
