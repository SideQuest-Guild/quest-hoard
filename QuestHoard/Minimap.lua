-- QuestHoard/Minimap.lua
-- Ways in from the minimap: QuestHoard's entry in the game's addon compartment (the minimap's addon list, through
-- the .toc's AddonCompartmentFunc), and a button on the minimap rim drawn by LibDBIcon-1.0 from a LibDataBroker
-- launcher, so minimap button collectors and broker bars list it as "QuestHoard". Left-click opens the list,
-- right-click the settings, shift-click starts or ends a round. The rim button can be hidden in the settings.

local _, ns = ...

local NAME = "QuestHoard"
local ICON = "Interface\\Icons\\INV_Misc_Bag_10"

local function click(mouseButton)
    if mouseButton == "RightButton" then
        ns.OpenOptions()
    elseif IsShiftKeyDown() then
        if QuestHoardDB.round.active then
            ns.EndRound()
        else
            ns.StartRound()
        end
    else
        ns.ToggleWindow()
    end
end

function QuestHoard_OnAddonCompartmentClick(_, mouseButton)
    click(mouseButton)
end

local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
if not (LDB and DBIcon) then
    return -- headless tests
end

local launcher = LDB:NewDataObject(NAME, {
    type = "launcher",
    label = NAME,
    icon = ICON,
    OnClick = function(_, mouseButton)
        click(mouseButton)
    end,
    OnTooltipShow = function(tooltip)
        tooltip:AddLine(NAME)
        local snap = ns.state and ns.state.snap
        if snap and snap.now.count > 0 then
            tooltip:AddLine(("%d ready: %s XP, %s of your level"):format(snap.now.count, ns.Thousands(snap.now.xp),
                ns.PctText(snap.now.pct)), 1, 1, 1)
        end
        tooltip:AddLine("Click for the list, shift-click to start or end a round, right-click for settings.",
            0.7, 0.7, 0.7, true)
    end,
})

--- Show or hide the rim button (Options.lua) and remember it.
function ns.SetMinimapShown(shown)
    QuestHoardDB.minimap.hide = not shown
    DBIcon:Refresh(NAME, QuestHoardDB.minimap)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    QuestHoardDB = QuestHoardDB or {}
    QuestHoardDB.minimap = QuestHoardDB.minimap or {}
    DBIcon:Register(NAME, launcher, QuestHoardDB.minimap)
end)
