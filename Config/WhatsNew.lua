-- "New in mUI": after an update with a big new feature, a small window pages through what's new
-- (picture, title, two sentences), once per account. Again via /mui news.
--
--   +- mUI · New ● ● ○ ------------------ [x] -+
--   |        [ picture 512x256 ]                |
--   |   Dungeon loot                            |
--   |   Click a boss on the dungeon map ...     |
--   +- [Back] ----------------------- [Next] --+
--
-- Pictures: Media/WhatsNew/<name>.blp (512x256), made from screenshots (names and chat blurred).
-- Seen entries: MeredanUIDB.newsSeen[id]. Fresh installs mark everything as seen (nothing is "new").
local _, ns = ...
local L = ns.L

-- Newest last, only the newest MAX_PAGES are shown. id stays fixed once released. draft = picture missing: only via /mui news, no popup.
-- setting = ns.db key: the page gets a "Turn on" checkbox (same value as in the settings), apply runs after.
ns.WHATS_NEW = {
    { id = "dungeon-loot", image = "DungeonLoot", title = "Dungeon loot",
      text = "Click a boss on the dungeon map to see its loot with drop chances, filtered for your class." },
    { id = "wishlist", image = "Wishlist", title = "Wishlist",
      text = "Star the loot you want. The wishlist shows where it drops, lets you try it on and ticks it off once you have it." },
    { id = "dungeon-quests", image = "DungeonQuests", title = "Dungeon quests",
      text = "All quests of a dungeon at a glance: done, still open, or where the quest giver stands." },
    { id = "sparkle", image = "Sparkle", title = "Sparkle", setting = "sparkle",
      text = "Herbs, ore, skinnable corpses and quest objects near you glitter in their own colour. Also in the settings under Quests > Helpers.",
      apply = function() if ns.UpdateSparkle then ns.UpdateSparkle() end end },
    { id = "class-quests", image = "ClassQuests", title = "Class quests",
      setting = "classQuestReminder", foreverOnly = true,
      text = "A message tells you when a class quest for a new ability is ready and where it starts. Click it for a map pin. Also in the settings under Quests > Helpers." },
    -- v0.5: the new look
    { id = "new-look", image = "NewLook", title = "A new look",
      text = "mUI has its own look now: deep frames, warm colours and gem accents, from the unit frames to every window." },
    { id = "frame-material", image = "FrameMaterial", title = "Iron or bronze",
      text = "Cool iron or warm bronze for all frames. Settings > Appearance > Frame material." },
    { id = "heading-font", image = "TitleFont", title = "Heading font",
      text = "Window titles in the Cinzel display font or in the mUI font. Settings > Appearance > Heading font." },
    { id = "class-art", image = "ClassArt", title = "Class animals",
      text = "Your class gets its own animals at the ends of the action bars. Or Blizzard's gryphons, or none: Settings > Appearance." },
    { id = "tooltips-v05", image = "Tooltips", title = "New tooltips",
      text = "Players, enemies and items with an icon, clear rows and a slim health bar. Item level, upgrades and your characters' counts sit below a divider." },
    { id = "level-up", image = "LevelUp", title = "Level up", foreverOnly = true,
      text = "A new level shows what waits at your class trainer and which class quest is ready. Click a class quest for a map pin." },
    { id = "class-trainer", image = "ClassTrainer", title = "Class trainer", setting = "trainerAdvice", foreverOnly = true,
      text = "The spellbook has a class trainer tab. At the trainer a gem marks the recommended ranks, and you see which ones you can skip while leveling." },
    { id = "class-quests-tab", image = "ClassQuestsTab", title = "Class quests at a glance", foreverOnly = true,
      text = "A new tab in the character window lists every class quest: done, in progress or still open. Click one to open the map with a pin." },
    -- v0.6
    { id = "macro-templates", image = "MacroTemplates", title = "Macro templates",
      text = "The macro window has a Templates tab: ready-made macros for your class, each with a short how-to. One click creates it for this character." },
    { id = "bag-favorites", image = "BagFavorites", title = "Bag favorites",
      text = "Alt + right-click an item and tick Favorite: it stays at the top of your bags with gold corners. Or drag items onto the Favorites heading." },
    { id = "small-map", image = "SmallMap", title = "Small map",
      text = "The square at the top right of the map switches to a small map above the chat. It fades while you move, mouse over shows it fully." },
    { id = "quest-cleanup", image = "QuestCleanup", title = "Quest log cleanup",
      text = "The broom next to the quest log filter lists your gray quests. Untick what you want to keep and abandon the rest in one go." },
    -- v0.7: professions
    { id = "profession-profit", image = "ProfessionProfit", title = "Craft what pays off",
      setting = "professionCraftInfo", foreverOnly = true,
      text = "Recipes show where missing reagents come from and what they earn, from your auction scan. Sort by skill-up chance or by profit.",
      apply = function() if ns.RefreshProfessions then ns.RefreshProfessions() end end },
    { id = "crafting-queue", image = "CraftingQueue", title = "Crafting queue",
      setting = "professionQueue", foreverOnly = true,
      text = "Click the hourglass to queue a recipe. Missing intermediates are queued too, one click crafts each step, and merchants offer what the queue still needs.",
      apply = function() if ns.RefreshProfessions then ns.RefreshProfessions() end end },
    { id = "roll-results", image = "RollResults", title = "Roll results stay",
      text = "Group roll results stay until you close them. Hover one to see every roll. Under Alerts you can let them go by themselves after you've looked at them." },
    -- v0.7.8
    { id = "character-stats", image = "CharacterStats", title = "Stats explained",
      text = "Stats in the character window are grouped by type, each in its own colour. Hover one to see what it does for you right now." },
    { id = "enchant-counter", image = "EnchantCounter", title = "Missing enchants", setting = "characterEnchants",
      text = "The character window counts the gear that still lacks an enchant. Hover the counter and the empty slots light up.",
      apply = function() if ns.Char then ns.Char.Refresh() end end },
    { id = "bubble-class-colour", image = "BubbleClassColor", title = "Who's talking", setting = "chatBubbleClassColor",
      text = "Chat bubbles get a thin line in the speaker's class colour. In chat, tank, heal and dps stand out in their role colour." },
    -- v0.8.0
    { id = "bis-rank", image = "BisRank", title = "How good is it, really?", foreverOnly = true,
      text = "Gear tooltips show its score, the gain over what you wear and its rank among everything you can get at your level. Weights from mUI, Pawn or Forever Leveling BiS, under Tooltip > Upgrade rating." },
    -- v0.9.0
    { id = "modules", image = "Modules", title = "mUI in modules",
      text = "mUI is now a base plus modules, still one download. Every area has its own checkbox in the addon list, and a module you turn off isn't loaded at all." },
    { id = "settings-window", image = "SettingsWindow", title = "A new settings window",
      text = "A start page with search, every area with its own tabs and a preview on every page. Your profile and layout sit right at the top." },
    { id = "tiers", image = "Tiers", title = "Essentials, Comfort, Complete",
      text = "Pick how much mUI does for you. The settings show everything up to your tier, and the setup asks for optional extras like the 3D portrait." },
    { id = "your-addons", image = "YourAddons", title = "Your addons, mUI's look",
      text = "Questie, RestedXP and RareScanner show up on mUI's map and tracker, Details and Bagnon in mUI's look. New addons are found at login and you pick who does the job." },
    { id = "protect-junk", image = "ProtectJunk", title = "Protect and clear out",
      text = "Alt + right-click an item to protect it or mark it as junk. Grey junk waits in a list you clear one click at a time, and BoE shows on gear that isn't bound yet." },
    -- beta = true: BETA label after the title (feature still in testing)
    { id = "auto-roll", image = "AutoRoll", title = "Automatic rolls", setting = "autoRoll", beta = true,
      text = "mUI rolls on group loot for you: greed, disenchant or pass, by quality. Upgrades and wishlist items stay yours, and the roll window counts down first. Settings > Loot > Rolls." },
    { id = "whisper-manager", image = "WhisperManager", title = "All whispers in one place", setting = "whisperManager",
      beta = true,
      text = "The speech bubble at the chat opens one window for whispers in game and on Battle.net. Each conversation keeps its history until you close it. Settings > Chat & alerts > Whispers.",
      apply = function() if ns.ApplyWhispers then ns.ApplyWhispers() end end },
    -- v0.9.17
    { id = "bag-arrange", image = "BagArrange", title = "Your own bag order", setting = "bagArrange", draft = true,
      text = "The four arrows in the bag header let you drag the categories into your own order, junk at the top or ammo at the bottom. Right-click one to lock its place.",
      apply = function() if ns.ApplyBagArrange then ns.ApplyBagArrange() end end },
}

local W, H, PIC_W, PIC_H = 600, 500, 512, 256
local MAX_PAGES = 5 -- only the newest released pages; older ones drop out (their pictures stay for the website)

-- released (non-draft) pages, newest MAX_PAGES, oldest first
local function Released()
    local list = {}
    for _, e in ipairs(ns.WHATS_NEW) do if not e.draft then list[#list + 1] = e end end
    while #list > MAX_PAGES do table.remove(list, 1) end
    return list
end
local window, pages, index

local function Seen()
    MeredanUIDB.newsSeen = MeredanUIDB.newsSeen or {}
    return MeredanUIDB.newsSeen
end

local function Render()
    local UI = ns.UI
    local entry = pages[index]
    window.picture:SetTexture(ns.MEDIA .. "WhatsNew\\" .. entry.image)
    window.title:SetText(L[entry.title])
    window.beta:SetShown(entry.beta and true or false)
    window.text:SetText(L[entry.text])
    for i, dot in ipairs(window.dots) do
        dot:SetShown(i <= #pages and #pages > 1)
        dot:SetVertexColor(unpack(i == index and UI.ACCENT or UI.MUTED))
        dot:SetAlpha(i == index and 1 or 0.45)
    end
    local setting = entry.setting and not (entry.foreverOnly and not ns.IS_FOREVER) and entry.setting
    window.toggle:SetShown(setting and true or false)
    if setting then window.toggle:SetChecked(ns.db and ns.db[setting] == true) end
    window.back:SetShown(index > 1)
    window.next.Text:SetText(index < #pages and L["Next"] or L["Done"])
end

local function Close() window:Hide() end -- OnHide marks the pages as seen

local function CreateWindow()
    local UI = ns.UI
    window = CreateFrame("Frame", "MeredanUIWhatsNew", UIParent)
    window:SetSize(W, H)
    window:SetPoint("CENTER", 0, 60)
    window:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings window it can be opened from
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    ns.SetScript(window, "OnDragStart", "OnDragStart WhatsNew.lua:151", window.StartMoving)
    ns.SetScript(window, "OnDragStop", "OnDragStop WhatsNew.lua:152", window.StopMovingOrSizing)
    UI.Box(window, ns.RuneBackground(0.98), true)
    tinsert(UISpecialFrames, "MeredanUIWhatsNew")
    ns.SetScript(window, "OnHide", "OnHide WhatsNew.lua:155", function()
        for _, e in ipairs(pages or {}) do if not e.draft then Seen()[e.id] = true end end
    end)
    ns.RuneFrame(window)

    local head = UI.Text(window, 15, "LEFT")
    head:SetPoint("TOPLEFT", 16, -16)
    head:SetText("m|cff8ecbb4UI|r  ·  " .. L["New"])
    window.dots = {}
    for i = 1, MAX_PAGES do -- page marks: gems like the active tabs
        local dot = UI.Diamond(window, 4)
        dot:SetPoint("LEFT", head, "RIGHT", 16 + (i - 1) * 14, 0)
        window.dots[i] = dot
    end
    local close = UI.IconButton(window, "Close", Close, 26)
    close:SetPoint("TOPRIGHT", -10, -10)
    local headLine = window:CreateTexture(nil, "ARTWORK")
    headLine:SetColorTexture(1, 1, 1, 0.08)
    headLine:SetPoint("TOPLEFT", 0, -44)
    headLine:SetPoint("TOPRIGHT", 0, -44)
    headLine:SetHeight(1)

    local frame = CreateFrame("Frame", nil, window)
    frame:SetSize(PIC_W, PIC_H)
    frame:SetPoint("TOP", 0, -62)
    UI.Inset(frame)
    window.picture = frame:CreateTexture(nil, "ARTWORK")
    window.picture:SetAllPoints()

    window.title = window:CreateFontString(nil, "OVERLAY")
    window.title:SetFont(ns.DISPLAY_FONT, 20, "")
    window.title:SetTextColor(unpack(UI.TEXT))
    window.title:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -16)
    window.beta = UI.BetaBadge(window)
    window.beta:SetPoint("LEFT", window.title, "RIGHT", UI.BetaGap(), 0)
    window.text = UI.Text(window, 13, "LEFT", UI.MUTED)
    window.text:SetPoint("TOPLEFT", window.title, "BOTTOMLEFT", 0, -8)
    window.text:SetWidth(PIC_W)
    window.text:SetWordWrap(true)

    -- "Turn on" for features that are off after an update; same value as the settings checkbox
    window.toggle = UI.LabelCheck(window, L["Turn on"], function(_, on)
        local entry = pages[index]
        if not (entry and entry.setting and ns.db) then return end
        ns.db[entry.setting] = on
        if entry.apply then entry.apply() end
    end)
    window.toggle:SetPoint("TOPLEFT", window.text, "BOTTOMLEFT", 0, -12)

    local footLine = window:CreateTexture(nil, "ARTWORK")
    footLine:SetColorTexture(1, 1, 1, 0.08)
    footLine:SetPoint("BOTTOMLEFT", 0, 48)
    footLine:SetPoint("BOTTOMRIGHT", 0, 48)
    footLine:SetHeight(1)
    window.back = UI.Button(window, L["Back"], function()
        index = math.max(1, index - 1)
        Render()
    end, 110)
    window.back:SetPoint("BOTTOMLEFT", 12, 12)
    window.next = UI.Button(window, L["Next"], function()
        if index < #pages then
            index = index + 1
            Render()
        else
            Close()
        end
    end, 160)
    window.next:SetPoint("BOTTOMRIGHT", -12, 12)
    window.next.Text:SetTextColor(unpack(UI.ACCENT))
end

-- Settings button badge: newest entry not opened via the button yet
local function Newest()
    for i = #ns.WHATS_NEW, 1, -1 do if not ns.WHATS_NEW[i].draft then return ns.WHATS_NEW[i].id end end
end
function ns.WhatsNewUnopened() return Newest() ~= nil and MeredanUIDB.newsOpened ~= Newest() end

-- entries = list to page through (default: all released); fromButton = opened from the settings
function ns.ShowWhatsNew(entries, fromButton)
    if fromButton then MeredanUIDB.newsOpened = Newest() end
    entries = entries or Released()
    pages = entries
    if #pages == 0 then return end
    if not window then CreateWindow() end
    index = 1
    Render()
    window:Show()
    window:Raise()
    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
end

ns.AddCommand("news", L["What's new in mUI"], function() ns.ShowWhatsNew() end)

-- After login: unseen entries, unless the setup wizard is up (fresh character) - then later
ns:On("PLAYER_LOGIN", "WhatsNew.lua:249", function()
    ns.After("Timer WhatsNew.lua:250", 4, function()
        local seen = Seen()
        local known = false
        for _, data in pairs(MeredanUIDB.chars or {}) do if data.setupDone then known = true end end
        if not known then -- fresh install: nothing is new
            for _, e in ipairs(ns.WHATS_NEW) do seen[e.id] = true end
            MeredanUIDB.newsOpened = Newest()
            return
        end
        local setup = _G["MeredanUISetup"]
        if (setup and setup:IsShown()) or InCombatLockdown() then return end
        local unseen = {}
        for _, e in ipairs(Released()) do if not seen[e.id] then unseen[#unseen + 1] = e end end
        if #unseen > 0 then ns.ShowWhatsNew(unseen) end
    end)
end)
