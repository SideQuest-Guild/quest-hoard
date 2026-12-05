-- QuestHoard/Options.lua
-- QuestHoard's page under the game menu's Options > AddOns (Settings.RegisterAddOnCategory), the same API
-- QuestPing and SideQuest use on Forever. Every row reads and writes the QuestHoardSettings field the addon reads
-- (account-wide: one switch holds on every character); an unset field means the default. /hoard options, the
-- list's Settings button, the tracker's cog and a right-click on the minimap button open it.

local _, ns = ...

local category

function ns.OpenOptions()
    if category then
        Settings.OpenToCategory(category:GetID())
    else
        ns.Say("the settings aren't available on this client; /hoard help lists the commands.")
    end
end

if not Settings then
    return -- no modern Settings API (headless tests)
end

local function header(name)
    SettingsPanel:GetLayout(category):AddInitializer(
        Settings.CreateElementInitializer("SettingsListSectionHeaderTemplate", { name = name }))
end

local function button(name, text, onClick, tooltip)
    SettingsPanel:GetLayout(category):AddInitializer(CreateSettingsButtonInitializer(name, text, onClick, tooltip,
        true))
end

local function checkbox(key, name, default, tooltip, onChange)
    local variable = "QUESTHOARD_" .. key:upper()
    local setting = Settings.RegisterAddOnSetting(category, variable, key, QuestHoardSettings, Settings.VarType.Boolean,
        name, default)
    Settings.CreateCheckbox(category, setting, tooltip)
    Settings.SetOnValueChangedCallback(variable, onChange or ns.Refresh)
end

local function dropdown(key, name, default, choices, tooltip, onChange)
    local variable = "QUESTHOARD_" .. key:upper()
    local setting = Settings.RegisterAddOnSetting(category, variable, key, QuestHoardSettings, Settings.VarType.String,
        name, default)
    Settings.CreateDropdown(category, setting, function()
        local options = Settings.CreateControlTextContainer()
        for _, c in ipairs(choices) do
            options:Add(c[1], c[2])
        end
        return options:GetData()
    end, tooltip)
    Settings.SetOnValueChangedCallback(variable, onChange)
end

local function register()
    category = Settings.RegisterVerticalLayoutCategory("QuestHoard")
    Settings.RegisterAddOnCategory(category)

    header("Turn-in round")
    checkbox("auto", "Auto round", true,
        "A round runs by itself while a quest is ready to turn in, with the arrow on the next stop, and ends once "
            .. "they're all in. Ending one yourself holds it off until another quest becomes ready.")
    checkbox("hearth", "Use your Hearthstone", true,
        "When it's ready and Polestar knows your inn, put the Hearthstone on the one leg of the round it saves "
            .. "most on (at least two minutes), usually the last, long one.")
    checkbox("autoArrow", "Arrow follows the round", true,
        "Point the arrow at the round's next stop, and on to the next one after each turn-in: Polestar's arrow when "
            .. "Polestar is installed, else TomTom's (the one Questie uses), else the game's waypoint. Off: the arrow "
            .. "points only when you click a stop.", function()
            if QuestHoardSettings.autoArrow == false then
                ns.arrowState = nil
            end
            ns.Refresh()
        end)
    checkbox("portals", "Count a party Mage's portals", true,
        "When a Mage in your party is alive, online and within 100 yards, plan with their city portals: the tracker "
            .. "says whom to ask when a portal is the quickest way to the next stop.")
    checkbox("tracker", "Show the tracker", true,
        "The small window with the next stop, its distance, its XP and Skip, while a round runs.", ns.UpdateTracker)
    button("Round", "Start / End", function()
        if QuestHoardDB.round.active then
            ns.EndRound()
        else
            ns.StartRound()
        end
    end, "Start a turn-in round, or end the one running. Also /hoard start and /hoard end.")

    header("List")
    dropdown("order", "Order", "round", { { "round", "Round order (quickest first)" }, { "xp", "Most XP first" } },
        "How the list sorts the quests ready to turn in.", ns.UpdateWindow)
    button("Your round order", "Reset", ns.ResetOrder,
        "Drop the order you dragged the stops into and go back to the quickest one.")
    button("Bag cleanup", "Open", ns.ToggleBags,
        "Quest items in your bags that no quest you can still do needs: what to sell, delete or bank. Needs "
            .. "Polestar's quest database. Also /hoard bags.")

    if ns.EllesmereInstalled() then
        header("Look")
        dropdown("look", "Theme", "auto", { { "auto", "EllesmereUI" }, { "blizzard", "The game's" } },
            "EllesmereUI's flat panel, font and accent colour for the tracker and the bag cleanup list, or the "
                .. "game's own look.", function()
                ns.ApplyTrackerLook()
                ns.ApplyBagsLook()
            end)
    end

    header("Window and button")
    button("Turn-in list", "Open", ns.ToggleWindow, "Every quest ready to turn in. Also /hoard.")
    local minimap = Settings.RegisterProxySetting(category, "QUESTHOARD_MINIMAP", Settings.VarType.Boolean,
        "Minimap button", true,
        function() return not (QuestHoardDB.minimap and QuestHoardDB.minimap.hide) end,
        function(shown)
            if ns.SetMinimapShown then
                ns.SetMinimapShown(shown)
            end
        end)
    Settings.CreateCheckbox(category, minimap,
        "QuestHoard's button on the minimap rim: click for the list, shift-click to start or end a round, "
            .. "right-click for these settings. QuestHoard is also in the minimap's addon list either way.")
    button("Positions", "Reset", function()
        ns.ResetWindow()
        ns.ResetTracker()
    end, "Put the list and the tracker back where they start.")
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", register)
