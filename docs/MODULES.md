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
| `api.Font(role)` | font file, `"body"` or `"display"` |
| `api.Colors()` | `accent`, `text`, `muted`, `heading` as `{ r, g, b }`, and `panel` (the window background) as `{ r, g, b, a }` |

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
- `api.VERSION` is the API version of the installed mUI. It only grows, so code written for version 1 keeps working.

## Good to know

- WoW Forever hides some combat values from addons (secret values). Check with `issecretvalue(v)` before you compare or calculate anything that comes from units or combat.
- Don't change Blizzard frames or action bars in combat. `api.AfterCombat` helps.
- If something in this API is missing for your plugin, open an issue on GitHub and describe what you're building.
