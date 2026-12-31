# MeredanUI Changelog

## v0.9.27 (Hotfix)
- Fixed: the roll window for group loot could stay on the screen after the time was up

## v0.9.26 (Hotfix)
- Fixed: Questie's icons were missing on mUI's map with Questie 12.21 and newer
- Fixed: the spell cards of the spellbook and the professions overview showed through other windows in front of them

## v0.9.25
- Questie: new setting to show its icons on the continent map. Off by default, because many icons can slow down the map. Settings > Quests > Questie
- Bags: new setting "Favorites in their own row". Turn it off and other categories can sit next to your favorites
- Bags: the gold corners on favorites are smaller now, and you can turn them off
- Spellbook: the class trainer tab hides when there is nothing left to learn and comes back with new spells
- Info bar: the guild and friends lists show the highest levels first
- Fixed: character window stats showed dashes while the game locks them, for example in combat
- Fixed: Lua error on the Skills tab of the character window in combat
- Fixed: Blizzard's stance bar could lose its place and show a warning when mUI's action bars are off
- Fixed: the buff button could stop reacting to clicks after a group member left
- Fixed: the newest lines in the chat history were cut off
- Fixed: the tip about unspent talent points came up more than once

## v0.9.24
- Guild window: the member list next to the chat shows class icon, rank and note, and how long someone has been offline. Hover a member to see their other characters (matched by the same member note). The Overview tab lists who has been away the longest
- Emote bar: voice emotes. The megaphone on the bar switches to a second set with its own 12 spots: "Help me!", "Incoming!", "Charge!" and more
- Professions: when a trainer tells you who teaches the next rank, click the name to open the map with a pin
- RestedXP: pause button in the quest tracker. It hides the arrow, map icons, lines and items of the guide until you continue
- Info bar: Shift+drag a field on the bar to change the order. The bars at the bottom centre move down when the info bar is at the top or hidden
- Bags: "Show all categories" while arranging also shows the empty ones, "Only this character" gives a character its own order
- Bags: protected items can no longer be sold or deleted, a right-click at a merchant does nothing
- Pet XP bar: stays at max level while your pet still gains XP, has its own visibility setting and takes the place of your XP bar when that is hidden
- Restock: only buys ammo for your level and tells you when a merchant has none. If you are out of fitting ammo it still buys a small reserve
- Crafting queue: icons and numbers instead of long texts, the amount to buy is always readable
- Group tools: a slim grip at the screen edge instead of the arrow
- Fixed: arranged bag categories moved back to their default place while they were empty
- Fixed: the group tools arrow covered the quest tracker on the left side
- Fixed: the icon for recent allies in chat sat above the text line

## v0.9.23
- RestedXP: the waypoint arrow can now sit in the upper middle of your screen, with the current objective and the distance below it. Settings > Quests > RestedXP > Arrow. The small arrow in the quest tracker stays the default
- Fixed: item tooltips and the professions window also counted items of characters of the other faction or on another server. A character that is missing now shows up again after logging in with it once

## v0.9.22
- Appearance: new Interface width for wide screens. Wide or Narrow keeps mUI closer to the middle of a 21:9 or 32:9 screen instead of the far edges. Settings > Appearance > Interface width, the setup assistant asks on wide screens
- Clock: 12-hour time. All mUI clocks (minimap, info bar, AFK screen, chat and whisper timestamps) follow the "24-hour mode" checkbox in the game's clock window
- Clock: right-click the minimap clock or the info bar time to open the game's clock window (24-hour mode, alarm, stopwatch). Left-click still opens the calendar

## v0.9.21 (Hotfix)
- Fixed: the weapon skill reminder said on every login that you haven't learned fist weapons, although you had
- Fixed: "Copy report" in the developer tools still showed an empty window while the chat module was off

## v0.9.20 (Hotfix)
- Fixed: saving, renaming and deleting your own talent builds in the talent advisor threw an error
- Character window: right-click an equipped item with a use effect (like an on-use trinket) to use it, out of combat
- Character window: equipped items show their cooldown
- Settings: Screen margin steps are now Small / Standard / Large, like Size
- Fixed: an error for every minimap marker of Pretty Wide Quest Log with Questie

## v0.9.19 (Hotfix)
- Fixed: switching specs put the new spec's spells into free action bar slots, even ones you had cleared

## v0.9.18 (Hotfix)
- Fixed: with the info bar at the top it covered the XP bar. Everything at the top of the screen (XP bar, minimap, buffs, damage meter, quest tracker, toasts) now stays below it
- Fixed: a blocked action in combat when the damage meter showed up while the quest tracker sat on the left
- Fixed: "Copy report" in the developer tools showed an empty window
- Fixed: "Show as bar" in the reputation list could block the action bar layout in combat

## v0.9.17
- Bags: arrange the categories yourself. The four arrows in the bag header (or a right-click on a category name) let you drag them into your own order, a right-click locks one in place. Settings > Bags > Arrange button
- Info bar: new Volume field. Mouse wheel makes it louder or quieter, a click mutes all sound. Settings > Minimap & info bar
- Whisper manager: R (Reply) and Shift-R (Re-Whisper) open the whisper window on the right conversation, with the cursor in the input
- Whisper manager: new keybinds Next whisper and Previous whisper switch between conversations. Options > Keybindings > MeredanUI
- Quest log: Shift-click a quest to track or untrack it, while typing it still links the quest
- Quest log: at the limit of 25 tracked quests a click says so, empty boxes turn gray and Track all shows the count
- Fixed: Track all could never be switched off with more quests than the tracking limit
- Fixed: with "Only in the whisper window" R and Tab in the normal chat did not work
- Fixed: the chat window could stay a bit too high after being moved twice in a row
- Fixed: Carrot on a Stick did not swap your trinket back after using the Hearthstone while mounted
- Fixed: the friends list showed "Lvl 0" when Battle.net sends no level

## v0.9.16
- Quests: the quest tracker can sit on the left, right below the damage meter, with the quest items to the right of it. Settings > Quests > Position
- Quests: on the left the tracker moves up when the damage meter is off, and toasts stay next to it
- Info bar: can sit at the top of the screen. Settings > Minimap & info bar > Position
- Info bar: never gets wider than the screen, long fields of other addons get shortened and show the full text in the tooltip
- Info bar: click the spec field to switch your spec (dual spec in Forever, spec menu in Retail)
- Damage meter: option to hide it while you play solo, it shows up again as soon as you join a group
- Settings: NEW shows again on pages that got new settings since you last opened them
- Changelog: hotfix versions are marked as such
- Fixed: fields from other addons showed up twice in the info bar
- Fixed: reagent names in the professions window stayed empty until you clicked the recipe again

## v0.9.15
- Auction house: results show upgrades for your character. An arrow with the gain in percent, blue when it becomes an upgrade at a higher level, or "Empty slot"
- Auction house: sort the results by clicking the column headers (name, level, price or upgrade)
- Auction house: the result tooltip shows the real stats of "of the Bear", "of the Whale" and other random-stat items, like Blizzard's
- Auction house: level range next to the search, a level range alone also starts a search
- Auction house: a small X at the filter button shows that a filter is on and resets it
- Auction house: lists load more auctions while you scroll, the "Load more" button is gone
- Auction house: the tooltip of your own auction shows the highest bidder or the buyer
- Auction house: posting several single auctions at once shows the progress on the button, a click stops the rest
- Auction house: the buyout has to be above the bid, the price turns red otherwise
- Auction house: when the game's option to fill in a price is off, mUI leaves the price empty too
- Auction house: Tab and Shift-Tab move between the search fields and the fields of the sell form
- Mail: attaching an item puts its name in an empty subject, "+2" for more items. A subject you typed stays
- Auto roll: recipes you can learn get their own choice (Need, Greed or Leave to me). Settings > Loot > Rolls
- Carrot on a Stick: put on while you ride, your trinket goes back when you get off. Settings > Bags > Riding
- Flight map: a question mark shows where you turn in finished quests. Settings > Minimap & info bar
- Attack with abilities: traps, Disengage, Flare, fear and other crowd control never start an attack. Hunter shots leave Auto Shot alone, so pressing a shot on cooldown no longer stops it
- Minimap: Blizzard's AddOns menu is hidden while mUI's addon bar is on, the bar already shows all of its addons
- Settings: new settings carry a NEW label until you have opened their page
- Plugin API 4: the rest of mUI's window parts in API.UI (Title, EditBox, ArrowButton, LabelCheck, OpenList, CloseList, ScrollArea, Card, CardTint, CardTintState, ShowHelp, HideHelp) and the field and hover colours

## v0.9.14
- Plugin API 3 for plugin authors: mUI's style helpers (pixel-exact sizes, borders, icons, frame colours), safe hooks and timers, own parts on bag, bank and guild bank slots, filters and an own bar in the merchant window, access to unit frames, action buttons and the chat position, more nameplate widget info and a toast event. Type definitions for code editors, the guide and the example plugin are updated
- Developer tools: errors inside plugins go to the error log with the plugin's name, and the copied report lists the installed plugins
- Healer layout: the group frames sit above the cast bar, everything tied to them moves up with them
- DBM and BigWigs: the bars above the player frame follow it when the layout moves it, also when they load later
- Settings window: it closes when combat starts and opens again on the same page afterwards. Opened in combat, it shows once combat ends
- Quest tracker: the scrollbar only shows while the mouse is over the tracker
- Menus: check boxes are pixel-sharp and keep their left edge in scrolling menus
- Setup: the last button says Done
- Settings: the option for NPC speech pop-ups is gone, WoW Forever has none
- Fixed: a real cast during the preview (/mui t) showed Blizzard's cast bar

## v0.9.13
- Healer layout: every group and raid frame has fixed spots for your spells. Your HoTs sit bottom right, each in its own spot, so nothing slides around when one runs out. The spell you keep on one person sits top right (Power Word: Shield, Abolish Poison, Light's Vigil), with Weakened Soul or Forbearance in grey underneath. Debuffs you can remove sit bottom left, at the same size as the HoTs
- Healer layout, per class: Priest Renew, Prayer of Mending and Contingency Plan. Druid Rejuvenation, Regrowth and Wild Growth. Shaman Riptide. Paladin Blessing of Freedom, Protection and Sacrifice
- Healer layout: the frame border only lights up for debuffs you can remove, and the boss debuff in the middle is a bit smaller
- Preview (/mui t): the group frames show the healer spots with sample HoTs
- Whisper manager: new chat style Messenger, the conversation shows as speech bubbles. Settings > Chat & alerts > Whispers > Chat style. The window has the same height with the list on top or on the left
- Whisper manager: Battle.net conversations are shared by all your characters
- Fixed: HoTs and shields never showed on the group frames in the healer layout
- Fixed: a Lua error in the quest tracker's Guide tab with a timed quest

## v0.9.12
- New (BETA): whisper manager. A speech bubble at the chat opens one window for all whispers, in game and on Battle.net. Conversations show as cards with the player's initial, the window shows name, level and zone, and has its own input line. Detach it from the chat, pin it anywhere, and it keeps each conversation's history until you close it. Turn it on under Settings > Chat & alerts > Whispers
- Chat: the input line has the same deep frame as the minimap and damage meter
- Minimap: the mail icon lines up with the coordinates and sits in the corner while they are hidden. Texts and icons that show on mouseover fade in and out
- Fixed: the minimap showed through the AFK screen
- Fixed: a reagent in the professions window could show no name until the recipe was clicked again
- Settings: the NEW label next to What's new sits right after the text

## v0.9.11
- Quest tracker: with a RestedXP guide, quests with a time limit stay on top of the Guide tab as a short line with their name and the time left
- Fixed: a whisper tab could show another player's lines after a reload, or the name of a closed whisper tab. Whisper tabs no longer keep their lines over a reload, they stay in General

## v0.9.10
- Item and button frames catch the light like the window frames: lit at the top, darker at the bottom. This covers action bars, bags, character, mail, merchant, loot, toasts and more
- Bags: items that start a quest show only the "!" on mUI's gold border, without a second yellow frame
- Fonts: the heading font has Cyrillic letters, so Russian names no longer show as boxes
- Dungeon maps: Excavation Site: Wetlands has a soft outline and boss pins with portraits for Saltspine, Shadetooth and the Relic Guardian. Highland Horror is no longer listed, he stands outside in the zone
- Chat: spells with a rank (e.g. Thunder Clap) shift-clicked into chat arrive as links again. The game sent them with the rank in the name, which the server turned into plain text
- Fixed: a stance or form on an action bar started auto attack

## v0.9.9
- Fixed: classes without totems (e.g. hunters) saw empty buttons from the shaman totem bar, above the action bars and at the top of the screen

## v0.9.8
- Shaman: the totem bar no longer sits between the action bars. It now shows where the stance bar is, above the Alt bar, and follows the stance bar setting (Settings > Action Bars), so it can be set to mouseover or hidden

## v0.9.7
- mUI has a Discord server now. The settings window has a Discord button at the bottom right of the start page, a click shows the invite link ready to copy
- Auction house: shift-click an item in your bags, a chat link or the professions window to search for it, like in Blizzard's auction house
- Professions: the recipe icon shows how many items one craft makes, like "3" or "2-4"
- Professions: at the top of your rank (e.g. 150/150), "Sort: Skill-up" groups recipes by their colour again and a hint says to learn the next rank at a trainer. The filter "Only with skill point" is gone, the sort covers it
- Professions: skill bars show a bonus from gear or buffs in green, like "132 (+2) / 150"
- Tooltip: new optional setting "Compared item on the tooltip's spot". When comparing, the item you look at moves aside and your equipped item takes the tooltip's spot. Off by default
- Settings: Tooltip has its own tile in the settings window
- Toasts line up with the damage meter frame again, both with mUI's meter and with Details
- Minimap: its frame sits exactly on the screen margin now, in line with the tooltip, the damage meter and the toasts

## v0.9.6
- Mail: the address book only lists your own characters on the same realm and of the same faction, with their full name. The list starts fresh, so each character shows up again after its next login

## v0.9.5
- Mail: your own characters in the address book now show their first and last name, so sending to them works. Older entries are completed from mUI's character list

## v0.9.4
- Loot: automatic rolls (beta). mUI can roll on group loot for you, with greed, disenchant or pass by quality, after a short countdown in the roll window. Upgrades, wishlist items and things you haven't collected yet stay your choice. Off by default, under Settings > Loot > Rolls
- Settings: features that are still being tested carry a BETA label

## v0.9.3
- Professions: the recipe has its own Queue line below Create, with "Add" for the amount you picked and "Add all". Add all queues as many as you can make, counting your bags first, then your bank, then reagents you can buy from vendors
- Talents: while you have a free point, the advisor's next talent glows softly around its frame
- World map: the full map also shows places the game only draws under the mouse, like Stormwind on the Elwynn Forest map
- Fixed: role checks caused an "action blocked" error. The automatic role confirmation is gone, the game's role check window already picks your current role
- Fixed: raid markers didn't show on friendly nameplates (NPCs and players you can't attack). They now sit above the name

## v0.9.2
- World map: the mouse wheel zooms smoothly at the cursor, without fixed steps
- RestedXP: without a chosen guide, the Guide tab in the quest tracker shows a Choose guide button with RestedXP's guide list in mUI's look. RestedXP only picks a guide by itself on level 1 characters
- Quest window: a green arrow marks rewards that are better than what you wear or fill an empty slot
- Chat keeps 1000 messages instead of 128, so a message you scrolled up to read no longer disappears in busy channels
- Fixed: without right action bars the quest tracker sat too close to the screen edge, and after hiding the bars it only moved back after a reload
- Fixed: "New addons found" and the end of the setup could fail to reload the interface. They now ask in a short dialog

## v0.9.1
- Fixed: the "Dark" theme kept green health bars on the player and target frames after the first update, and mUI's own windows stayed brown
- Fixed: with the Air frame material, windows didn't line up with the micro menu
- Fixed: chat text was indented. It now starts in line with the chat tabs, with or without the chat background
- Background opacity now applies to every mUI background the same way: windows, unit frames, bars, slots, minimap and meters. Tooltips and menus stay readable. "Solid" is gone, it looked the same as Standard
- Shared features: addons that share the upgrade rating (Pawn, Forever Leveling BiS, CheapUpgrades) are one row with ticks
- Plugin API 2 for plugin authors: talent tooltips, toasts, info bar fields (LibDataBroker too), item tooltip lines, bag badges, events, /mui commands, map pins and nameplate widgets. The guide and the example plugin are updated

## v0.9.0
- mUI is now a base addon plus modules. It stays one download, and every area (unit frames, bags, map, chat and more) has its own folder with its own checkbox in the addon list. A module you switch off isn't loaded at all. Your settings and profiles stay as they are
- Support for other addons comes as modules too (Questie, RareScanner, RestedXP, Bagnon, Details, Plater, Immersion, DBM and BigWigs). Each one only loads when its addon is installed, and mUI ticks or unticks it in the addon list by itself
- New addons found: one window lists every newly installed addon that does a job mUI also does. Pick mUI or the addon per area, with one reload at the end
- Plugins: other authors can write their own mUI modules, with their own page under Plugins in the settings. A guide and an example are on GitHub
- New settings window with a start page and search, areas with tabs, profile and layout at the top, a preview on every page and a bar that counts the changes waiting for a reload
- Essentials, Comfort and Complete replace Classic/Comfort and Simple/All. The setup asks for your tier and has a new step for optional extras. The switch in the settings window only changes what you see, never what is on
- Themes and frame materials are their own module
- Upgrade rating shows Simple (arrows and percent) or Advanced (score, gain and BiS rank)
- Unit frames have a new Auras tab with auras per row, only your own debuffs per frame and a live preview
- Buffs and debuffs get their own size steps. The time bar is gone, the time sits inside or below the icon. Spells you never want to see can be hidden
- Target and focus frames show every buff of an enemy target, removable ones first
- New screen margin setting (Narrow, Standard, Wide)
- RestedXP Guides: the guide as a second tab in the quest tracker, mUI's arrow, its items and targets in the quest item bar, step pins on the map and minimap and route lines on mUI's map
- RareScanner: rares, treasures and events on mUI's world map, alerts, loot and tooltips in mUI's look
- Details fades out of combat like mUI's own meter, and its tooltip opens next to the window
- Bags: protect items with Alt+right-click, delete grey junk from a list, mark items as junk to sell them, and see BoE on items that aren't bound yet. Favorites and marks are saved per character
- Professions: the list is sorted by what you can make right now, profit and queue open as docked windows, and the queue shows a chain with a button per step. The crafting queue is now part of the professions window
- Trainer: recommended spells per talent spec with the spec icons. After a level-up a toast lists the spells still open for your spec
- The level-up display shows what grew and the new talent point
- Check boxes in every mUI window and menu are filled boxes instead of ticks
- Faster: the world map opens and zooms more smoothly, and the quest tracker, bags, chat and nameplates do less work. The settings search no longer stalls on the first letter
- Fixed: "Open all" in the mailbox stopped before the last mail
- Fixed: Blizzard's Press and Hold Casting didn't work on mUI's action bars
- Fixed: RestedXP's target and item windows showed up in the middle of the screen, and a target button kept the cooldown of the item before
- Fixed: the aura duration sat slightly off centre
- Fixed: the "No offers" hint in the auction house ran past the sell form

## v0.8.3
- Fixed: the upgrade rating showed fishing poles as a huge upgrade. "Increased Fishing" no longer counts as weapon skill

## v0.8.2
- Fixed: sharing a quest from the quest tracker or world map during combat caused an error. You now get "You can't do that while in combat", and sharing works normally after combat
- Fixed: the "Windows" heading showed twice in the settings (bags and professions)

## v0.8.1
- World map: zooming is smooth again and the continent and Azeroth maps open quickly with Questie installed. mUI turns on Questie's "Hide Icons on Continent Map" once while mUI's map is on
- Quest tracker: no more small hitches when quests update
- Settings: mUI's own windows (map, merchant, mailbox, auction house, spellbook and more) moved from Skins to Modules. Skins now only holds looks for Blizzard's windows
- Fixed: gold showed "k" for copper on English clients
- Fixed: when the auction house doesn't answer a full scan, mUI now says why and the button waits out the 15 minutes

## v0.8.0
- Upgrade rating on WoW Forever: gear tooltips show the item's score, the gain over what you wear and its rank among everything you can get at your level ("43% of best · #43 Back"). The rank shows as text or as a bar, or not at all
- Choose where the stat weights come from: mUI's own, a Pawn scale or Forever Leveling BiS. Edit mUI's weights per class and talent tree with the pencil next to the profile
- `/mui bis <slot>` lists the best items you can get now for a slot
- Settings > Tooltip has its own Upgrade rating group
- Gold tooltip: only characters of your faction and ruleset count, with the faction and ruleset on top
- Every search box has an X to clear it
- RareScanner: its rare alert looks like an mUI toast and sits at the top of the toast column. Click to target still works as before
- Spellbook: new display option to show only spells that aren't on any action bar
- Bags: enchanters get a disenchant button in the bag window. Click it, then the item
- mUI is now also in French, Spanish, Italian and Portuguese
- Fixed: right-clicking bag items could stop working after opening the bags for the first time in combat
- Fixed: the mail icon at the minimap stayed after reading the last letter
- Fixed: gold taken from mail was reported twice
- Fixed: "This session" in the gold tooltip counted all your gold after logging in
- Fixed: a Lua error in the auction house after a failed search
- Fixed: scrolling the settings could move a slider under the mouse, for example the button count of bar 8
- Fixed: some addons showed up twice in the addon bar, or with a question mark

## v0.7.9
- Fixed: items in the bags (hearthstone, potions, food) could stop working on right-click until a reload
- Selling a profession tool anyway: Shift+right-click it, then right-click it again
- Fixed: the auction house, merchant and currency display no longer interfere with your bags

## v0.7.8
- Character window: stats are grouped by type, each group with its own colour and icon
- Hover a stat for what it does: regeneration from Spirit, damage reduction from armor, hit, crit, dodge and the rest, in the game's own words. Weapons also show your weapon skill, resistances the expected resist
- Item tooltips show what a stat gives you right behind its line, for example "+10 Agility [+0.5% Crit, +20 AP]", also in the compare tooltip. Spirit is left out. Settings > Tooltip > Items
- Character window: a counter shows how much of your gear still lacks an enchant. Hover it and the empty slots light up. Also when you inspect someone. Settings > Tooltip > Items
- Chat: tank, heal and dps (and words like healer or dd) stand out in their role colour with a role icon that follows your icon style. Settings > Chat
- Chat bubbles: a thin line in the speaker's class colour. The tail now always sits in the middle and no longer jumps. Settings > Chat
- Fixed: 3D portraits in the health bars stayed visible on the AFK screen
- Fixed: selling junk showed the money message twice
- Fixed: a health bar could show up in item tooltips

## v0.7.7
- Professions: the crafting queue has its own tab on the right, with the steps on one side and the shopping list on the other
- One queue for all your professions with one shopping list. If the next step belongs to another profession, the button opens it for you. Intermediates from another profession are planned too once you have opened that profession
- Queue any amount, for example 5 grinding stones even if your reagents only cover one
- Intermediates lying in your bank go on the shopping list instead of being crafted again
- Create works off the queue when the recipe is part of it
- Recipe list shows how often you can craft something: from your bags, with bank and alts, and with vendor reagents. Hover the numbers for details
- Skillet counts as another addon for professions. While it is on, the mUI profession window steps aside
- New: shared features. If another addon does a job mUI does too (Leatrix Plus, Pawn, CheapUpgrades, Auctionator), you pick mUI, the addon or both for each one. Only that feature switches off, the addon stays on. Settings > Modules or /mui shared
- Upgrade lines only show on the normal item tooltips, no longer on other addons' hidden tooltips
- Fixed: switching back to another addon on the Modules page didn't enable it for your character
- Fixed: the picked option in the setup sometimes lost its accent edge

## v0.7.6
- Fishing: double right-clicking into the water recasts while your line is out. Clicking the bobber still just catches the fish
- Beast Training opens with "Learnable only", so you only see what your pet can actually learn. The filter button always shows the filter that is really set, and the count at the bottom no longer calls every pet ability learnable
- World map: shift-clicking the waypoint pin links it in chat without an error
- Battle.net friend requests no longer cause a Lua error

## v0.7.5
- New icon set: all status icons on the unit and group frames (combat, resting, dead, ghost, leader, ready check, summon, offline, phase …) as rendered 3D icons with their colour built in
- New setting Look > Icons: choose between the new 3D icons and the flat icons
- Role icons: DPS now has its own icon (a dagger). Tank, healer and DPS icons can be turned on and off one by one under Group frames > Role icons. DPS is off by default
- Pets wear their owner's class colour on every frame, including target of target

## v0.7.4
- Cast bar: new setting Unit frames > Cast bar position, in the player frame or above the action bars. The default still follows your layout
- The cast bar above the action bars is slimmer, with the spell name on the left and the time on the right. It sits right on the bars below and only leaves room for the stance bar when that bar is always shown. A stance bar on mouseover shows on top of the cast bar
- Healer layout: the group frames use the space the slimmer cast bar frees up
- Tick marks on channelled spells now work with Forever's spell ranks (Drain Life, Mind Flay, Arcane Missiles, Blizzard, Tranquility, Volley and more). Cast bar setting "Full"
- All icons and emoji redrawn in high resolution, so they no longer look pixelated
- New combat icon, crossed broadswords in a warm ember colour
- Status icons on the unit and group frames (combat, resting, dead, leader, ready check …) are drawn pixel-exact for your screen and get a clean drop shadow instead of the dark rim
- Dungeon maps: drop chances from Forever, loot for Kirtonos, more Forever quests and markers for summoned bosses (Valthalak, Kormok, Hel'nurath, Ezra Grimm)
- Bags: own sections for poisons, sharpening stones, oils, conjured items, reagents, engineering items and keys
- Upgrades: updated stat weights for hunters, tanks and feral druids, mages and warlocks are now rated per talent tree

## v0.7.3
- New: optional chat background in four steps (None, Light, Medium, Dark) under Chat > Background. A soft strip sits behind every message, fading in on the left and out to the right, and it fades out together with its message
- New messages fade in while they slide into the chat, and faded messages fade back in smoothly when you hover the chat
- Info bar: the guild and friends fields list who's online on hover, with level, class colour and zone. Battle.net friends playing WoW are counted and listed in the friends field
- Info bar: the spec field shows the talent tree with the most points instead of the class name, the tooltip lists the points per tree
- Info bar: even spacing between all fields, and the tooltips got a cleaner heading
- XP bar in the colour of your unit frames. Class colour, Blizzard's purple, the sage green or a dark grey, depending on the theme
- Bags sit right above the micro menu while the second chat window is on
- Checkboxes in setting grids look like all other checkboxes
- Fixed: stack counts and item levels in the bags were cut off at the bottom
- Fixed: the +20 and +100 buttons in the auction house now step to full amounts (1, 20, 40 …)

## v0.7.2
- Weapon masters: weapons you can still learn name the nearest weapon master of your faction in the tooltip, and the city maps mark weapon masters with their own icon. Hover it to see what each one can still teach you. Masters in the same shop share one marker. If Questie already shows its weapon masters, mUI leaves the map to Questie
- Loss of control alert (stunned, feared, silenced …) in the mUI look, with the icon in an item frame. Position and timing stay Blizzard's. Can be turned off under Skins
- Friend notifications show the name a bit larger
- Professions window: the status icons list each missing reagent with a short summary, alts added up

## v0.7.1
- Roll results in a group stay on screen until you close them (X on hover). Hovering shows every roll in a compact list with the same icons as the roll frame, the item tooltip sits on the icon
- New setting Alerts > Roll results. With a time set, a result stays until you've hovered it once and then goes after that time, shown by a small countdown. At most three stay at the top, more wait and move up
- Grey and small texts use a slightly thinner font, also the category names in the bags
- Professions window: reagent sources as icons with numbers instead of names, missing reagents in red without the extra word
- Key labels on the action bars sit inside the icon, smaller on the stance and pet bar
- Settings: the gem in front of headings sits centred on the text

## v0.7.0
- New: crafting queue in the professions window. Click the hourglass next to the amount to queue a recipe. Missing intermediates you can craft yourself are queued as their own steps, and one click (or a key binding) crafts the next step. The queue stays after logout
- New: shopping list for the queue with what you still lack and where to get it (bank, alts, vendor and auction prices). With the auction house open, the magnifier searches it there
- New: merchants that sell reagents your queue still needs show them at the top with a "Buy all" button. It buys exactly the missing amount, only on click
- The profit box in the professions window uses icons instead of labels, hover them for details
- Reagent cards and recipe details have more room, and the details scroll when a recipe has many reagents
- The filter buttons in the professions window and auction house use the same filter icon as the map
- Fixed: the banner art in the professions and trainer windows showed a double edge

## v0.6.18
- New: the professions window shows where missing reagents can come from (bank, an alt, craftable here, vendor). Hover the small icons for details
- New: sort recipes by skill-up chance or by profit
- New: every recipe shows its profit from mUI's auction house scan, once with the full material value and once counting the materials you already have. Turn it on or off under Windows > Professions
- Fixed: with Immersion's "Hide interface", the 3D portraits in the player and target frames stayed on screen during NPC talks
- Fixed: the spell card text in the professions window sits centred on the icon again

## v0.6.17
- New: buff helper for mages, priests, druids and paladins. A button at the top of the notifications shows the next player nearby or in your group who lacks your buff. Click it or use a key binding to buff them, then the next one comes up. Weaker ranks get overwritten, and low-level players get the strongest rank they can take
- New: quest log cleanup. The broom next to the quest log filter lists your gray quests, untick what you want to keep and abandon the rest in one go
- New: bag size (Small, Medium, Large) and bag width (Narrow, Medium, Wide) under Bags, independent of the UI size. The bank grows with the bag size
- New: weapon skill reminder. Equipping a weapon whose skill is far below your level, or one you haven't learned, shows a short notification
- Notifications show long texts in full (up to three lines) with a lighter font. The queue entry stays on one line and shows the first dungeon plus how many more
- Fixed: items in the reagent bag had a light frame around their icon

## v0.6.16
- New: every character keeps its own screen layout, even when several characters share one profile. Pick the right layout once on each character
- New: minimap size setting (Small, Medium, Large) under Minimap & info bar, independent of the UI size
- New: fishing key binding. One key casts and the same key reels in once the bobber bites (Esc > Key Bindings > MeredanUI)
- mUI's key bindings now have their own MeredanUI section instead of sitting under AddOns

## v0.6.15
- New: frame material "Obsidian" for a fully dark look. Near-black frames with a faint sheen and black-grey backgrounds
- New: the group frames show a mana bar for every mana user, not only the healer
- New: boss portraits on the dungeon map of the Hall of Thanes
- Fixed: dragging a spell off an action button no longer casts it. Blizzard's "Lock action bars" option now works with mUI's bars
- Fixed: in dungeons, the tooltip of a mob could show a party member's health bar colour, sticking out of the tooltip
- Fixed: in dungeons, party members' nameplates show just their name in class colour, and their totems no longer get nameplates
- Fixed: aggro and your own heals over time didn't show on the group frames
- The auction house scan starts faster and shows that it's waiting for the server

## v0.6.14
- Fixed: the mUI settings and the game menu could stay open on top of each other. Opening the game menu now closes the settings, and its mUI button always opens them
- Fixed: an error when hovering items in the merchant's buyback tab
- Fixed: with Immersion, a quest with a single reward item showed an empty reward frame
- Under the hood: the inspect, collections and friends windows open without replacing Blizzard's own functions, which could cause blocked actions

## v0.6.13
- New: mUI is now available in French
- Fixed: an empty row of stance buttons showed above the action bars on classes without stances, such as hunters
- Fixed: longer texts no longer run past buttons and search boxes

## v0.6.12
- Fixed: with Immersion's "Hide interface" option, the minimap arrow and icons stayed on screen during conversations, and afterwards the minimap could stop reacting to clicks and tooltips until a /reload

## v0.6.11
- New: quest log and tracker show quest levels the same way, in the quest's difficulty color with a "+" for elite quests
- Fixed: the dungeon boss progress in the tracker was lost after dying and running back as a ghost
- Fixed: the exit button for flights and vehicles no longer twitches when it appears, and it now also shows up during combat
- Under the hood: micro menu, minimap buttons and the quest tracker keep their place without interfering with Blizzard's layout code, which could cause blocked actions

## v0.6.10
- New: with the class color theme, the pet frame uses your class color
- Fixed: using potions, food or other items from the bags could be blocked ("action blocked") after opening and closing the bags
- Fixed: warnings and a blocked action around the stance bar when Blizzard's Edit Mode updated its layout

## v0.6.9
- New: a transparent look. The background opacity setting has a new step "Transparent", the new theme "Glass" shows health bars as a light, see-through fill, and the new frame material "Air" replaces the metal borders with one fine line
- New: every theme in the theme dropdown has a short tooltip that explains it
- New: the small world map can be resized with the grip in its bottom right corner
- New: auction house price check. "Check prices" in My Auctions compares each of your auctions with the cheapest offer from other players and marks it as undercut, cheapest or only offer
- New: shopping lists in the auction house. Right-click an item to add it to a list, click a list in the Buy tab to see all its items with their cheapest price
- New: the auction history shows item links in their quality color, with a tooltip on hover and shift-click to link them in chat
- Fixed: the auction house could freeze the game for a moment when opening large categories
- Fixed: skinned windows no longer show a dark strip next to their scrollbars

## v0.6.8
- Fixed: an error with Immersion when a quest showed objectives text in the reward panel

## v0.6.7
- New: a Credits page in the settings, with thanks to the people who helped shape mUI
- New: experience, reputation and honor bars each have their own visibility setting under Settings > Minimap & info bar
- Dungeon maps: Ruins of Lordaeron now shows the ruined city instead of the Undercity below it
- Dungeon maps: The Drowned City map now shows the whole dungeon
- Dungeon maps: boss markers for Ruins of Lordaeron, The Drowned City, Krol'dok Stronghold and Alcaz Prison
- Dungeon maps: entrance swirl for Krol'dok Stronghold, and a more precise one for Ruins of Lordaeron
- Fixed: the boss "The Butcher" in Ruins of Lordaeron is now called The Baron, like in the game
- Fixed: Immersion's reward panel no longer has an empty strip at the bottom
## v0.6.6
- New: Immersion support. With Immersion loaded, mUI's own conversation and quest windows step aside and Immersion gets the mUI look (talk box, answer buttons, objectives and rewards with upgrade arrows)
- New: a sun or moon next to the minimap clock shows whether it is day or night. In RP mode a larger one sits in the top right corner
- New: type the amount directly in the profession window. When you craft several, the create button fills up and the amount counts down
- The exit button for flights and vehicles now matches the mUI look
- Fixed: Blizzard's day/night icon peeked out behind the minimap and stayed visible in RP mode
- Fixed: the tabs at the top of the guild bank could overlap

## v0.6.5
- New: choose how long chat messages stay visible before they fade (20, 40 or 60 seconds) under Settings > Chat
- Quest tracker: the quest sign and level now use the quest's difficulty color, and objective text is easier to read
- Fixed: the mail icon on the minimap could come back after you had emptied your mailbox

## v0.6.4
- New: the talent advisor has level 60 PvE builds for every spec, one for dungeons and one for raids. Druids get separate bear (tank) and cat (damage) builds, for leveling too
- The Balance druid leveling build is updated for the reworked talent tree
- Fixed: upgrade arrows ignored your talents and scored every character as if it were specced into its first talent tree
- Upgrade arrows: bear druids are scored as tanks (based on the form you used last)
- Upgrade arrows: more stamina or armor now always counts as better, and the arrow shows for every improvement
- Upgrade arrows: dodge, parry, expertise, weapon skill and Feral Combat on items now count
- Upgrade arrows: updated stat weights for all classes (Retribution paladins valued haste far too high)
- Fixed: the class trainer tab listed spell ranks you had already replaced with a higher rank

## v0.6.3
- Both chat windows now match the width of the bar below them: the main chat lines up with the emote bar, the second chat window with the micro menu
- Each chat window only shows its own tabs on mouseover
- The second chat window's tab now fades like the main chat tabs
- Chat tab names line up with the left edge of the chat
- With the second chat window on, the tooltip sits above it instead of covering it

## v0.6.2
- New: choose how many buttons the Shift and Alt bars and the extra bars 7 and 8 have (Settings > Action bars > Buttons): 2, 4, 6, 8, 10 or 12. The bars stay centered, bars 7 and 8 stay two rows high

## v0.6.1
- Fixed: right-clicking a sharpening stone or weapon oil in the mUI bags was blocked
- Fixed: "Interface action blocked" when the guild window was open in combat

## v0.6.0
- New: favorites in the bags. Alt + right-click an item and tick Favorite: it stays at the top of your bags with gold corners. You can also drag items onto the Favorites heading
- New: optional second chat window bottom right for Trade chat, with its own copy button. Settings > Chat > "Set up second chat window", the setup wizard asks for it too
- New: small map above the chat (square button at the top right of the map). It fades while you move, mouse over shows it fully
- New: health and power text for player and target (Settings > Unit frames): value, percent, value and percent, value / max or off. The power text can be white or in the colour of the resource
- New: every settings page is sorted into clear sections, checkboxes sit in two columns
- New: OpenMap, Mapster and Leatrix Maps are detected. While one of them is enabled, the mUI map stays off
- Group frames show a mana bar for everyone who uses mana when the group has no roles assigned
- The "New in mUI" window only shows the five newest pages
- Fixed: enchanting through the trade window (the other player's "Will not be traded" slot) did nothing
- Fixed: using items from the mUI bags could be blocked now and then
- Fixed: "Interface action failed" when the map was open in combat with the mouse over a quest pin
- Fixed: inspecting a player showed most equipment slots as empty
- Fixed: boss names in the Hall of Thanes, the Drowned City and Krol'dok now match the game

## v0.5.16
- Fixed: items in the mUI bags could be blocked when used in combat

## v0.5.15
- Fixed: with Attack with abilities on, openers from stealth (Garrote, Cheap Shot, Ambush, Pounce, Ravage) failed with "You must be stealthed". Auto attack no longer starts while you are stealthed
- Player tooltips are tidied up again when the game rebuilds them (level line, race and class)

## v0.5.14
- Fixed: the setup could show up again on characters that had already finished it
- The mail icon on the minimap goes away once only read letters are left

## v0.5.13
- New frame material: Class metal (Appearance page, Frame material). Every character gets its own muted metal in its class colour, from brass for warriors and verdigris for hunters to copper for druids. Window frames, action buttons, item borders, dividers and the action bar end caps all take it on

## v0.5.12
- New Templates tab in the macro window: ready-made macros for your class, each with a short how-to, in English and German. Only macros for spells you already know can be created, and they are saved as macros for this character
- Players who are away or busy show <AFK> or <DND> after their name in the tooltip and on the target frame
- Distant NPCs (hostile and neutral) show their name again before their nameplate appears

## v0.5.11
- Right-click the gold display (info bar or bags) to forget a character you deleted or no longer play. Its gold, its items in tooltips and its mUI settings are removed

## v0.5.10
- PvP flag at a glance: while you are flagged, your faction crest sits as a faint watermark in your health bar. Hidden in battlegrounds and arenas
- Elite and rare at a glance: the classic dragons are back. Gold for elite, silver for rare and rare elite, on the target frame, on enemy nameplates and in the tooltip
- Enemy nameplates show the level in front of the percent, in the difficulty colour (grey, green, same level, orange, red, ?? for bosses)
- The target frame always shows the level. Long names are shortened instead of pushing the level out
- Players of the other faction who are not flagged for PvP show their name again
- Hardcore mode: your death number (#15) above YOU DIED, taken from the game's own statistics
- Fixed: Hardcore mode could not log you out. Logging out now starts when you click Try again
- Fixed: closing Beast Training left its list and Train button on screen, and casting it again did not close it
- Fixed: using an armor kit, oil or similar item while the character window was open closed the window
- Fixed: the mail icon on the minimap stayed after emptying the mailbox

## v0.5.9
- Fixed: game settings mUI changes only for a while (for example by RP mode) are now handed back properly. Before, things like enemy nameplates could stay hidden and neither the key binding nor the setting turned them back on
- Fixed: zooming out of the world map during combat no longer causes a blocked action message
- In dungeons, raids and battlegrounds, friendly pets and NPCs no longer get Blizzard's full nameplate bars. Blizzard doesn't let addons touch friendly nameplates there, so they stay off; players still show their names
- Fixed: /fstack no longer throws errors on nameplates in dungeons

## v0.5.8
- Attack with abilities. Harmful spells on mUI action buttons now also start your auto attack (Comfort style, can be turned off)
- Spells, professions and toys in the spellbook cast when you release the click, so dragging them onto a bar no longer casts them by accident
- New spell ranks automatically replace the previous rank on your action bars, and newly learned spells go to the first free slot (Comfort style)

## v0.5.7
- Battlegrounds got the full mUI treatment. The flag score at the top is now one versus board with both faction crests, and every capture lights up a gem. A small flag pulses on the crest while a team holds the enemy flag
- Flag carriers get their own mUI frames in the boss frame column, with the carried flag next to them. A click targets the carrier, and the quest log moves aside just like it does for boss frames
- The battleground scoreboard has a new look with faction crests, crests on the team tabs, a faction glow on every row and a gold band on your own row. The Honor column is no longer cut off and the team tabs show their full names
- Russian names and chat now show properly. The mUI fonts include Cyrillic letters, and the chat no longer drops Cyrillic text
- Nameplates get a thin gold frame on mouseover instead of a white wash over the health bar
- The tooltip Blizzard drew over soft-targeted nameplates is turned off, so you get the normal mUI tooltip on mouseover
- Recent allies are marked with a small icon behind the name in the tooltip instead of an extra line
- Fixed: several Lua errors in battlegrounds (buff reminder, ready check, AFK screen, scoreboard)

## v0.5.6
- The dungeon panel on the map now covers every dungeon open in Forever: bosses with their loot and drop chances, plus a quest tab. Loot and quests are updated from the latest guides, including Shaper's Terrace
- Boss pins on dungeon maps with several floors now sit on the floor where the boss really stands (Scholomance, Blackrock Spire, Dire Maul, Gnomeregan and more)
- Shadowfang Keep has a clearer map: four floors that fill the frame instead of seven mostly empty ones
- City of Dalaran has a new map in the same style as the other dungeons, with boss pins at their real spots

## v0.5.5
- Hunters: while Aspect of the Cheetah or Aspect of the Pack is up, its action bar button pulses with a turquoise edge, faster when a fight starts. Both aspects daze you when hit, so they are easy to forget. On by default in the Comfort style, can be turned off on the Action bars page
- New just-for-fun Hardcore mode (Appearance page, off by default). When you die the interface fades out, YOU DIED appears with who killed you and with what, plus a mocking line from a well-known NPC. Try again logs you out to character select after 20 seconds, Keep playing cancels it. A Test button shows the screen without dying. Not available on official Hardcore realms
- Talent advisor build names now follow your client language

## v0.5.4
- Fixed: Beast Training could not teach your pet anything (Lua error on Train and All learnable). It now opens in the mUI trainer window with your pet, its training points and a working Train button
- The pet tab of the spellbook shows how many abilities you learned at a pet trainer but haven't taught your pet yet. Hover it for the list
- Bags: the Reagents tab is gone, everything in the reagent bag sorts into the normal categories. Its free slots count as free and fade while you hold something that isn't a reagent
- Bags: quiver and ammo pouch no longer get their own row of empty slots, one slot at the end of Ammo shows how many are free

## v0.5.3
- The damage meter background is now see-through, so it covers less of the game. Bars, names and numbers stay fully visible
- The XP bar and the pet XP bar are slimmer and slightly see-through

## v0.5.2
- New option "3D portrait in the health bar" (Unit frames page, off by default). Your character and your target appear faintly inside their health bars, zoomed to the head and facing inward. The model only shows over the health you have, so the missing part stays easy to read

## v0.5.1
- Fixed: a Lua error in combat when the threat of your target's target changed (nameplate colours)
- Fixed: Blizzard's trainer window no longer flashes up for a moment before the mUI trainer opens

## v0.5.0
- A whole new look for mUI. Warm dark panels, a deep window frame with a lit edge, Cinzel titles, gems for active tabs and bevelled buttons. Choose iron (default) or bronze for the frame material and Cinzel or the mUI font for headings
- Unit frames, group frames, nameplates, cast bars, auras, the minimap, the XP bar, the class bar and the action buttons all follow the new look, with shaded bars in thin shells and item frames around icons
- Every mUI window (merchant, quests, trainer, professions, auction house, talents, collections, maps, damage meter, bags, bank, mail, fishing bag) and the skinned Blizzard windows (guild, calendar, macros, group finder, game menu and more) use the same frames, buttons, tabs, fields and scrollbars
- Action bar end caps can show Blizzard's gryphons, an animal for your class, or nothing
- New tooltips with an item or class icon in a frame, Cinzel names, faction and classification on one line and a slim health bar. Lines other addons add get a divider, and long item texts wrap again
- New level-up display that lists the trainer spells waiting for you and the class quests you can start
- Class trainer help for every class. A new spellbook tab lists the spells still to learn, the trainer marks recommended spells and ones you can skip, and spell tooltips explain why
- Class quests in the character window, grouped by chain with their state. Click a quest to put a pin on the map. Quests only one of which can be done show as a single row
- Chat got new extras. The arrow keys move the cursor without Alt, and up and down bring back what you sent (also slash commands and Battle.net whispers) even after a reload. Hovering an item, spell or quest link shows its tooltip, and Ctrl or Shift with the mouse wheel jumps to the top or bottom or scrolls a page
- Chat Comfort extras. "inv" in a message becomes a link that invites the player (or asks to join when they are looking for more), the same message from the same player in public channels shows only once every 3 minutes, and known player levels appear at their names. Each can be turned off on the Chat page
- Bagnon, Details, DBM, BigWigs and Plater follow the new look as well
- Windows fade in when they open, and opening a window while the game menu is up now closes the menu instead of pushing it aside
- Bags show a square glow on new items, and the sparkle setting moved to the Bags page
- Better performance in groups and raids (status icons, info bar, action bars, nameplate threat colours)
- The "Skip single conversation options" helper was removed
- Fixed: the logout popup no longer grows every second
- Fixed: action bars on mouseover stay hidden while a window in front of them has the mouse
- Fixed: the chat input box stays hidden while you are not typing

## v0.4.7
- Repairs are now paid from your own gold by default. The guild bank is only used if you turn on the new "Repair from the guild bank" setting (Bags page)
- Fixed: on new characters the setup now opens after the intro cinematic instead of being closed by it
- Fixed: with Questie 12.8 the direction arrow in the quest tracker and Questie's icons on the mUI map work again
- Item tooltips no longer list every character for the Hearthstone
- Bags and bank show your gold like the info bar, and hovering it lists the gold of all your characters
- Bags: the bag slots are grouped (normal bags, special bags, reagent bag) with a small gap between the groups
- Bags: empty slots of special bags are headed with the bag's own name (e.g. your ammo pouch) instead of "Quiver"

## v0.4.6
- Character window: item name, item level and enchant next to every gear slot, and the window is wider. The inspect window shows the same
- Bags: every free slot is shown at the bottom across the full width, so you can drop items straight onto a free slot
- Bags: sections flow left to right and wrap, so the window is narrower and has no gaps
- Bags: quest items get a gold border, hearthstones a sage one, and Uncommon and better items a thicker quality border (bank and guild bank too). Borders stay visible on items with a cooldown
- Bags: the "One big bag" layout was removed, there is only the section layout now
- Fixed: class icons in chat grow with the chat font size again

## v0.4.5
- Player buffs start at the right edge of the player frame again and grow to the left. The shortest-running buff sits on the right; when the row is full, the longest-running ones drop out
- Questie: its quest icon on nameplates sits right next to the mUI bar and stays visible on your target

## v0.4.4
- Auction house: new "Scan auction house" button in the Buy tab with a progress bar – saves the cheapest price of every item (Blizzard allows a scan every 15 minutes). Searches and the Sell tab update prices too
- Item tooltips show the auction house price (×stack with the total). Red when a vendor pays more. Can be turned off on the Tooltip page (Comfort)
- Selling: copper prices for single items, and undercut buttons 0 % / 1 % / 5 % / 10 % – by default 1 copper below the cheapest instead of 1 silver
- Auction history, last used prices and scanned prices are now kept per server and faction, and characters with the same first name are told apart
- Quest tracker: sorted by level by default (the focus quest stays on top). The old order is still there as "Current zone first"
- Quest tracker: with "Collapse finished quests" the focus quest stays open, so you keep its arrow and distance
- Questie: its quest icon on nameplates sits right next to the mUI bar and no longer jumps when you target the unit

## v0.4.3
- Chat: new size setting (Small / Medium / Large) on the Chat page – Medium is the size you had so far, Large gives you a lot more room
- Fixed: rogue Poisons were missing in the professions window
- Removed the "Back to Blizzard" button again: mUI's game settings are temporary now, so there is nothing left to reset

## v0.4.2
- Game settings mUI needs for its look (nameplates, chat style, camera zoom, sparkle ...) are now only set while mUI runs and no longer saved by the game – if you remove mUI, your own settings are back on the next start
- mUI no longer changes the "always compare items" setting
- Item comparison: tiny differences (e.g. only a little stamina) show as "Slightly better" or "Slightly worse"
- XP bar tooltip: how far along the way to level 60 you are
- Accent colour can now also be Blizzard's own class colour (Look page)
- Look page: optional gryphons (Horde: wyverns) at the bottom action bars, gold brown frame borders, and a "Blizzard" theme with Blizzard's frame colours
- Quest rewards: the coin on the most valuable choice is bigger and sits on the item icon
- "Back to Blizzard" (Profiles page): resets chat and the game settings mUI changed to Blizzard's defaults and turns mUI off – handy before uninstalling
- Item comparison: one-handed weapons show main hand and off hand separately when you dual wield, and the off hand is no longer compared with a main hand score
- Item comparison: weapons your class can learn at a weapon master get a grey comparison
- Rogues can use one-handed axes and druids polearms (WoW Forever)
- Questie: click an icon on the minimap to make the quest active
- "What's new" shows the five newest pages
- Fixed: the right border of fields in the settings window was cut off
- Fixed: gryphon artwork in the wrong place after a reload in combat

## v0.4.0
- MeredanUI leaves beta: from now on regular releases, so the CurseForge app and other addon managers pick up updates with default settings. mUI is still in early access – feedback and bug reports are very welcome
- New Comfort helper: sparkle on the nearest herb, ore vein, quest object, chest or skinnable corpse – green for herbs, orange for ore, red for skinning (each only with the matching profession), yellow for quest objects, white for other objects like benches and mailboxes (own switch). Dimmed while out of reach, quest progress under the sparkle when you point at the object, off in combat (Quests page)
- New Comfort helper: class quest reminder. A toast tells you when a class quest for a new ability becomes available (Defensive Stance, Bear Form, Voidwalker, totems, Paladin mounts and more, including the new Forever quests) and where it starts for your race. Click the toast for a map pin with an arrow (Quests page)
- The Comfort style no longer turns on auto accept and auto turn-in of quests – both are opt-in on the Quests page now. Your current settings stay as they are
- "What's new" pages of new helpers have a "Turn on" checkbox
- Fixed a Lua error when reloading the UI in combat (quest item bar)
- Dungeon maps: Ragefire Chasm is now in the dungeon panel
- Dungeon maps: Wailing Caverns and Ragefire Chasm show WoW Forever's own loot and drop chances, including the new Forever items
- Dungeon maps: the "Quests" tab now also lists the new Forever dungeon quests and shows a faction icon for Horde or Alliance quests

## v0.4.0-beta.1
- Dungeon maps: a new panel next to the map shows the bosses with their portraits. Click a boss (in the list or on the map) to see its loot with drop chances, filtered for your class ("For me" / "All"). Items you have seen dropping in Forever get a check mark. Starting with Wailing Caverns, more dungeons follow one by one
- Dungeon maps: a "Quests" tab lists all quests of the dungeon for your race and class: done, in your quest log, or where the quest giver stands (click for a map pin, coordinates in the tooltip)
- Wishlist: star the loot you want. It opens in a window next to the map and in the character window, with the boss, drop chance, a try-on preview and your progress; item tooltips show "On your wishlist"
- New "What's new" window after updates with big new features, once per account. Open it again in the settings or with /mui news
- Questie: click an icon on the mUI map to make that quest the active one in the tracker (or set a map pin on the giver of a quest you don't have yet); "Hold Shift" for details now works on the mUI map
- Quest tracker: the objective with distance and arrow is shown for the active quest only
- Nameplates: a soft glow behind your hostile target
- Tooltip: "Rare", "Elite", "Rare Elite" or "Boss" behind NPC names (can be turned off)
- Emote bar: up to 12 emotes
- Fixed: a Lua error after reloading the UI in combat (quest item bar)

## v0.3.0-beta.6
- MeredanUI is now made for WoW Forever only
- New Comfort helpers, each with its own switch (all on with the Comfort style, off with Classic):
  - Quests: accept and hand in quests automatically, skip single conversation options; hold Shift to pause. Grey quests, reward choices and quests that cost gold or materials are left alone
  - Quest window: a gold coin marks the reward with the highest vendor value
  - Accept summons (out of combat) and resurrections, decline duels from strangers, skip cinematics you have seen before
  - Buff reminder: a toast for missing class buffs, outdated buff ranks and expired weapon oils or stones; the ready check counts classic elixirs
  - Item tooltips show how many you have on your other characters (bags, bank, mail, worn)
- Camera zooms further out for everyone
- Class touches: class icon in player tooltips and in front of names in guild, group, raid and whisper chat, class icon in the character window, class line in the tooltip in class colour, optional accent in your class colour (Appearance)
- Player buffs above the player frame: one row, shortest left to longest right
- Questie support: Questie icons on the mUI world map, mUI's quest tracker shows the turn-in NPC, the nearest objective with distance and a direction arrow coloured by distance, Questie-style right-click menu and Ctrl-click waypoint, new "Quests" settings page, Questie's settings window in the mUI look
- Other addons: Plater, Bagnon, Details, DBM, BigWigs, Bartender4 and others are detected. Pick in the setup or once in a dialog whether the addon or mUI does the job; mUI's settings for that part are greyed out while the addon is in charge
- Bagnon, Details, Plater, DBM and BigWigs get a matching mUI look and fixed spots that fit the mUI layout (each can be turned off)
- Dungeon maps: Blackrock Spire with all six floors, cleaner Zul'Farrak and Alcaz Prison maps; bosses without a portrait show a ring with a question mark
- Chat tabs "General" and "Combat Log" follow your game language
- Fixed: the bank closed right after opening it through a banker's conversation option
- Fixed: a disabled nameplate, bag or damage meter addon could switch off mUI's own module
- Lua errors from MeredanUI are reported anonymously through the Wago app (only if you use it), so bugs get fixed without a report
- Performance: nameplates, threat bar, quest tracker and idle work do much less

## v0.3.0-beta.5
- Dungeon maps: almost every dungeon and raid now has a new mUI map made from the game's own data, including all floors. Blackrock Spire, City of Dalaran and Alcaz Prison keep their previous maps for now
- Dungeon maps: floors are picked from a dropdown next to the dungeon name instead of a row of buttons
- Boss positions on the new maps still need to be checked and are not exact everywhere yet. If a boss is in the wrong spot, please let us know (feedback welcome!)
- World map: raids that are not in WoW Forever (Molten Core, Blackwing Lair, Zul'Gurub, Ahn'Qiraj, Naxxramas) are no longer shown; Onyxia's Lair is greyed out until it opens on December 9

## v0.3.0-beta.4
- Hall of Thanes: boss pins on the dungeon map
- Dungeon maps: a few boss and rare positions corrected (Wailing Caverns, Maraudon, Saltspine)

## v0.3.0-beta.3
- Dungeon maps on the world map (WoW Forever): click a dungeon portal to open its map, with boss and rare portraits where they stand. Ragefire Chasm, Wailing Caverns and the Hall of Thanes use new mUI maps made from the game's own data on a themed background; the other classic dungeons use Blizzard's maps for now
- World map: entrances of Forever's new dungeons are shown (approximate at first, exact once you have been inside)
- New fishing bag (WoW Forever): opens when you equip a fishing pole. Catches of the current fishing trip, catches per hour, lure bar (click to apply), fishing logbook per zone with escape rate, "Rare catch!" toasts. Right-click a catch to use it. Optional: double right-click into the world to cast (Comfort)
- Bags: fishing bag button in the header while a pole is equipped; keyring tab (WoW Forever, only with keys); quiver and ammo pouch always come last. The "Separate bags" layout was removed, it now uses "Sections"
- New skins: guild and communities window (incl. guild ranks), group finder, macros, calendar, hunter stable, battleground scoreboard, socketing, tabard, guild charter, clock, death recap, addon list, ready check, dressing room, quantity dialog
- Guild: overview tab with classes, level ranges, founding date and main/alt counts; members inactive for 14+ days are marked faintly red
- New collections window (WoW Forever)
- Queue status as a sticky entry on top of the toasts, with waiting time and all listed activities
- Action bars: three optional extra bars, new visibility "In combat", per-bar key binding and macro text, key binding text size
- Buffs & debuffs: new time display as a bar below the icon; permanent auras show no bar; sorted by remaining time
- Nameplates: friendly NPCs and companions on name-only mUI plates, new settings for which names to show, name size, NPC titles and companion owners
- Menus and tooltips: Surf Green highlights and section titles instead of Blizzard yellow
- Settings: larger window with new Modules, Skins and Changelog pages; background opacity setting; theme "Classic green" is now "mUI (sage)"
- Auction house and mailbox stay off when another auction or mail addon is loaded
- /mui help is shorter: settings, key bindings and preview
- Group frames: members joining during combat show up right away
- Performance improvements and many small fixes

## v0.3.0-beta.2
- Status bars now use MeredanUI's own flat texture; third-party bar textures were removed
- Mythic+: LibKeystone is no longer bundled; party keystones show when another addon (e.g. BigWigs) provides it
- Font license files are included next to the fonts

## v0.3.0-beta.1
- New group tools bar on the left edge, replacing Blizzard's raid leader bar: ready check, role check, 10-second countdown, unit and ground markers (work in combat), ping restriction and leave group. Shows only what you are allowed to use
- Legacy trees: cleaner background without the divider line
- New legacy window (WoW Forever): rewards, challenges (categories, search, filter, tracking, objectives) and the three legacy trees (spend points, apply, undo, reset) in the mUI look, tabs on the right. Respects Blizzard's unlock; /mui legacy opens a preview
- New flight map (WoW Forever): a large, centered window instead of the small square one. Zoom with the mouse wheel, drag to move
- Flight times: the flight map tooltip shows how long a flight takes, and the flight timer counts down from the first flight on. Known times come from your own flights, otherwise from built-in estimates (Classic times plus the new Forever routes, marked "approx."), including the Frequent Flier legacy talent
- Chat: "changed/left/joined channel" messages on zone changes are hidden
- World map: reveal the whole map and show level ranges on zone names, colored by your level, plus the zone's faction (Alliance blue, Horde red, contested yellow, with faction crests) (Comfort style, toggles in the map's Display menu). Forever has no level data for zones, so mUI brings its own, including the new Forever zones
- World map: map pin button moved onto the map; the map no longer opens zoomed in too far
- World map: dungeon and raid entrances work in WoW Forever (blue and green portal icons with name tooltip, larger on zone maps). For portals hidden in caves or mountains, hovering marks the outside entrances on the zone map (with a note, e.g. when a key is needed)
- Bags: items that fit an empty equipment slot get a green frame, and their tooltip says which slot they fill. Only gear your class can actually wear is marked (Comfort style, can be turned off)
- Upgrade marker is now a flat triangle. Tooltips show a green triangle for upgrades and a red one for downgrades next to the percentage
- Talent advisor: a star marks the recommended leveling build for each class
- Talents respect Blizzard's unlock level again (key and micro menu button show Blizzard's message instead of opening early)
- Quest tracker: timed quests show the remaining time in red with an hourglass, blinking during the last minute
- Quest tracker: cleaner right-click menu with the quest name as title and icons
- Battle.net toasts (friend online/offline, invites) now show up reliably
- Weapon skill in the info bar shows your main weapon (ranged weapon for hunters, main hand for everyone else)
- Profession overview: profession artwork fills the cards without Blizzard's frame
- New name option: last name only
- The setup wizard now reliably appears on every character that hasn't done it yet
- New command /mui legacy to preview the Legacy window
- Fixed a Lua error in the quest window

## v0.2.0-beta.4
- Every character gets its own profile, named after the character (first and last name in WoW Forever); existing characters keep their settings
- The setup wizard now appears once per character instead of once per account
- Friends, spellbook and profession windows can be opened and closed in combat again
- Chat snaps back into place if something else moves it
- Shorter realm names in the gold overview, e.g. "Koratal (RP)"

## v0.2.0-beta.3
- Cleaner release notes (English changelog)

## v0.2.0-beta.2
- Auction ledger: sold and expired auctions are now recognized correctly (sales no longer show up as "expired" or "cancelled")

## v0.2.0-beta.1
First public beta.

- All-in-one interface for WoW Forever and Retail (Midnight): unit frames, group and raid frames, action bars, minimap, info bars, nameplates, tooltip, chat, bags, bank, mail, auction house, damage meter, loot window and loot rolls
- Setup wizard with two styles (Classic / Comfort) and layouts for melee, ranged, tank and healer
- WoW Forever: own character, talent, spellbook, profession, trainer, vendor and quest windows; talent advisor with leveling builds; class reagents and ammo counter (arrows or bullets, matching your ranged weapon); swing timer, pet helper, spell ranks, flight timer
- Auction house: buy, sell, your auctions and a ledger (income, expenses, fees)
- Auto-restock of ammunition and class reagents at vendors
- English and German
