<!-- Project settings (CurseForge + Wago), not part of the description:
Name: MeredanUI - WoW Forever UI
Summary: All-in-one UI for WoW Forever, built from modules. Unit frames, bars, bags, chat, dungeon maps with boss loot and class trainer help, in iron or bronze.
Main category: HUDs
-->

> 🌐 **Website:** [meredanui.com](https://meredanui.com) – screenshots, install guide and FAQ
>
> 💬 **Discord:** [join the mUI server](https://discord.gg/BPCQ7KKdjH) – help, ideas and news
>
> 🛠 **Early Access** – mUI is actively developed by a single person. Things may break, and some features are still rough around the edges.
> Your feedback is incredibly valuable, every bug report and idea directly shapes the addon. Found something? Post it in #bug-reports on [Discord](https://discord.gg/BPCQ7KKdjH), or open an issue on [GitHub](https://github.com/bswebdes/MeredanUI/issues) if you prefer – a screenshot helps a lot.

**MeredanUI** is an all-in-one interface for **WoW Forever** with a look of its own. Deep frames, warm colours and small gem accents, in cool iron or warm bronze.
One download, one look, one settings window (`/mui`). Every part is its own module, so you can switch off what you don't need.

### Why mUI?
Like many players, I used one of the big all-in-one UIs for years and knew it inside out. But with every expansion it grew more
features, more options, more to set up – until I simply didn't enjoy it anymore. I went looking for
something simpler and never really found it.

When I came back to WoW and WoW Forever launched, I decided to build my own interface, one that looks
the way I always wanted and just works. It kept getting better, so now I'm sharing it.

The idea behind mUI:
- **Install it and be happy right away.** No hours of setup, no YouTube tutorials needed.
- **Fixed, clean layouts** instead of moving every frame yourself – you can adjust settings, but you don't have to.
- **An everyday helper.** The things I actually need while playing, in one place.
- **Made from one mould.** Everything looks like it belongs together, instead of a pile of old addons
  that are only barely kept alive.

New features are welcome – as long as they're genuinely useful and don't bloat it.

### New in 0.9
- **Modules.** mUI is now a base plus modules, still one download. Every area (unit frames, bags, map, chat and more) has its own checkbox in the addon list, and a module you switch off isn't loaded at all
- **A new settings window** with a start page, search, tabs and a preview on every page
- **Essentials, Comfort or Complete.** Pick how much mUI does for you. The setup asks once, and the settings show everything up to your tier
- **Your addons in the mUI look.** Questie, RestedXP Guides and RareScanner show up on mUI's map and tracker. Bagnon, Details, Plater, Immersion, DBM and BigWigs get the mUI look. New addons are found at login, and you pick who does the job
- **Plugins.** Other authors can write their own mUI modules with their own settings page. A short guide is on [GitHub](https://github.com/bswebdes/MeredanUI/blob/main/docs/MODULES.md)
- **Bags** with protected items, a junk list and a BoE marker on gear that isn't bound yet

### Highlights
- **Unit frames** for player, target, party and raid with a big name on top and health and power as numbers in the bar
- **Action bars**, micro menu and key binding mode
- **Bags, bank and mail** in one style, auto-restock of ammunition and class reagents at vendors
- **Auction house** with sell helper and a ledger (income, expenses, fees)
- **Chat** with link tooltips, your sent lines on the arrow keys, clickable invites, a spam brake, emoji and RP mode
- **Minimap**, info bars, XP and reputation bars, flight timer
- **Nameplates**, combat text, damage meter, loot window and loot rolls
- **WoW Forever extras** like class reagents and ammo counter (arrows/bullets by weapon), swing timer, pet helper, spell ranks
- **Dungeon maps** for WoW Forever with bosses where they stand, their loot with drop chances, all dungeon quests and a **wishlist** with try-on
- **Class trainer and class quests** for WoW Forever with leveling advice per spell rank
- **Comfort helpers**, each with its own switch. Sparkle on herbs, ore and quest objects, class quest reminders, auto quests, summons, buff reminders, item counts across your characters
- **Plays nice with other addons.** Questie, RestedXP Guides, RareScanner, Bagnon, Details, Plater, Immersion, DBM and BigWigs are picked up and styled to fit
- **Setup wizard** with three tiers (Essentials, Comfort, Complete), profiles and layouts

### Recommended: Questie
MeredanUI works best together with **[Questie](https://github.com/Questie/Questie)**. It is built right in, so it feels like part of mUI.
- Questie's icons sit on the mUI map – click one to make the quest active, hold Shift for details
- the quest tracker shows the nearest objective, its distance and an arrow that turns green as you get close
- turn-in NPCs and quest items come straight from Questie

### Commands
- `/mui` – settings (also via the addon menu at the minimap)
- `/mui t` – test mode
- `/mui help` – all commands

### Privacy
If you use the Wago app, MeredanUI sends anonymous statistics through Wago Analytics. That is which style, modules and helpers are switched on, and Lua errors from MeredanUI, so bugs get fixed even when nobody reports them. Nothing is sent without the Wago app.

### Languages
English, German, French, Spanish, Italian and Portuguese.

### About this project
MeredanUI is an **original addon**, written from scratch – it is **not a fork, port or edit** of another UI
(ElvUI, Tukui, etc.). It bundles a few open-source libraries and assets and uses public game data; all
of them are listed below with their license and a link. No textures, code or art from other UI addons
are included. These parts are
building blocks only (frame engine, button handling, media, data tables) – the layout, look, settings,
windows and all features are MeredanUI's own code. The source code is public on
[GitHub](https://github.com/bswebdes/MeredanUI) (all rights reserved).

To all addon authors: I really appreciate your work – mUI wouldn't exist without the inspiration I found
in yours. If you ever feel something in mUI crosses a line, please reach out. I'll gladly fix it.

### Credits
**Libraries** (unchanged, in `libs/`)
- [oUF](https://github.com/oUF-wow/oUF) – MIT License – unit frame engine; MeredanUI's frames, layout and look are its own
- [LibActionButton-1.0](https://github.com/Nevcairiel/LibActionButton-1.0) – BSD License – action button handling
- [LibSharedMedia-3.0](https://www.wowace.com/projects/libsharedmedia-3-0) – LGPL v2.1
- [CallbackHandler-1.0](https://www.wowace.com/projects/callbackhandler) – BSD License
- [LibStub](https://www.wowace.com/projects/libstub) – Public Domain

**Fonts, icons, emoji**
- Fonts "mUI" based on [Blue Highway](https://typodermicfonts.com) by Raymond Larabie – CC0 1.0 (public domain), renamed and letter spacing adjusted; Cyrillic letters from [Overpass](https://github.com/RedHatOfficial/Overpass) – SIL OFL 1.1
- [Cinzel](https://github.com/NDISCOVER/Cinzel) by Natanael Gama – SIL Open Font License 1.1
- [Cormorant](https://github.com/CatharsisFonts/Cormorant) (Cyrillic letters in the heading font) – SIL Open Font License 1.1
- [Material Design Icons](https://pictogrammers.com/library/mdi/) (Pictogrammers) and [Material Symbols](https://fonts.google.com/icons) (Google) – Apache License 2.0
- [Twemoji](https://github.com/twitter/twemoji) by Twitter, Inc. and contributors – CC-BY 4.0 (converted to game textures)

**Dungeon maps**
- All dungeon maps are built from the game's own data

**Data**
- Classic flight times: [InFlight Taxi Timer](https://github.com/LudiusMaximus/InFlight) by LudiusMaximus – used as a data table only, MeredanUI's flight timer and map are its own
- Dungeon entrance positions: [HandyNotes_DungeonLocations (Classic)](https://github.com/callie-g/HandyNotes_DungeonLocations-classic) – coordinates only
- WoW Forever stat weights: [WoWSims](https://github.com/wowsims) (MIT) presets and Forever Codex simulations
- Class quests and their chains: [QuestieDB](https://github.com/Questie/QuestieDB) (Forever data) – quest and NPC facts only, the reminder and the class quest list are MeredanUI's own
- Class trainer spells, levels and costs: [WhatsTraining](https://github.com/fusionpit/WhatsTraining) (MIT) – data only, the trainer tab and the advice are MeredanUI's own
- Leveling advice per spell rank summarised from public class guides (Warcraft Tavern, Method.gg) and Blizzard's WoW Forever class articles
- Game data (flight routes, maps, instances) from Blizzard via [wago.tools](https://wago.tools)

The full list with license texts is in `CREDITS.txt` in the addon folder.

---

> 🛠 **Early Access** – mUI wird von einer einzelnen Person aktiv entwickelt. Es kann noch Fehler geben, manches ist noch nicht ganz rund.
> Dein Feedback ist Gold wert. Jede Fehlermeldung und jede Idee formt das Addon direkt mit. Etwas gefunden? Poste es im [Discord](https://discord.gg/BPCQ7KKdjH) unter #bug-reports oder melde es auf [GitHub](https://github.com/bswebdes/MeredanUI/issues) – ein Screenshot hilft sehr.

**MeredanUI** ist ein Komplett-Interface für **WoW Forever** mit eigenem Look. Tiefe Rahmen, warme Farben und kleine Edelstein-Akzente, in kühlem Eisen oder warmer Bronze.
Ein Download, ein Look, ein Einstellungsfenster (`/mui`). Jeder Teil ist ein eigenes Modul, das du abschalten kannst. Komplett auf Deutsch verfügbar.

An alle Addon-Entwickler: Ich schätze eure Arbeit sehr. Ohne die Inspiration aus euren Addons gäbe es
mUI nicht. Wenn ihr das Gefühl habt, dass in mUI etwas nicht in Ordnung ist, meldet euch bitte. Ich
kümmere mich gern darum.
