-- QuestHoard/Tracker.lua
-- The round's small window: the next stop, where it is and how far, its XP and what's left, which arrow points
-- there (or why none does), and Skip. Shown while a round runs, unless switched off in the settings. Drag to
-- move; click the stop to point the arrow there again, the title to open the list, the cog for the settings.
-- Looks like the game's frames or EllesmereUI's (Look.lua).

local _, ns = ...
local QH = ns.QH

local WIDTH, HEIGHT = 360, 126
local GREY, PURPLE, RED = "|cff9d9d9d", "|cffb48cff", "|cffff6060"

local tracker
local ticker

local function savePosition()
    local point, _, rel, x, y = tracker:GetPoint(1)
    QuestHoardDB.trackerPos = { point, rel, x, y }
end

local function place()
    tracker:ClearAllPoints()
    local p = QuestHoardDB.trackerPos
    if p then
        tracker:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        tracker:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -250)
    end
end

--- Puts the tracker back where it starts (the settings' Reset).
function ns.ResetTracker()
    QuestHoardDB.trackerPos = nil
    if tracker then
        place()
    end
end

-- The highlight colour of the look: the game's purple, or EllesmereUI's accent.
local function accent()
    return ns.Look() == "ellesmere" and ns.AccentCode() or PURPLE
end

local function distanceText(stop)
    local here = QH.Here()
    local yards = here and QH.Yards(here, stop)
    if not yards then
        return ""
    end
    return " - " .. math.floor(yards + 0.5) .. " yd"
end

local function whereLine(stop)
    local line = GREY .. (QH.StopWhere(stop) or "?")
    if stop.via then
        return line .. "|r" .. accent() .. " - " .. QH.ViaText(stop.via) .. "|r"
    end
    return line .. distanceText(stop) .. "|r"
end

--- 45 -> "under a minute", 200 -> "4 min", 4000 -> "1 h 7 min".
local function minutes(seconds)
    if seconds < 60 then
        return "under a minute"
    end
    local m = math.ceil(seconds / 60)
    if m < 60 then
        return m .. " min"
    end
    return ("%d h %d min"):format(math.floor(m / 60), m % 60)
end

-- The current stop's leg from where you stand now: Polestar's estimate (or the straight line) again, as you move;
-- the planned leg when it's a hearth or a portal, or when there's no fresh estimate.
local function stepSeconds(stop)
    if stop.via then
        return stop.travel
    end
    return QH.TravelTime(nil, stop) or stop.travel
end

-- "This stop: about 4 min - whole round: about 23 min (+1 stop not timed)".
local function timeLine(route, stop)
    local step = stepSeconds(stop)
    local total, unknown = QH.RoundTime(route, step)
    local untimed = unknown > 0 and (" (+%d stop%s not timed)"):format(unknown, unknown == 1 and "" or "s") or ""
    return ("%sThis stop: %s  -  Whole round: %s%s|r"):format(GREY, step and ("about " .. minutes(step)) or "?",
        total > 0 and ("about " .. minutes(total)) or "?", untimed)
end

-- The arrow's line: "Arrow: Polestar", or why no arrow points at the stop.
local function arrowLine()
    local a = ns.arrowState
    if QuestHoardSettings.autoArrow == false then
        return GREY .. "Arrow: off in the settings (click the stop to point it)|r"
    elseif not a then
        return ""
    elseif a.arrow then
        return GREY .. "Arrow: " .. a.arrow .. "|r"
    end
    return RED .. "No arrow: " .. ns.WhyText(a.why) .. "|r"
end

local function applyLook(t)
    ns.LookBackdrop(t)
    local ellesmere = ns.Look() == "ellesmere"
    ns.LookFont(t.Title.Text, "GameFontNormal", 13)
    if ellesmere then
        t.Title.Text:SetTextColor(ns.Accent())
    else
        t.Title.Text:SetTextColor(1, 0.82, 0)
    end
    ns.LookFont(t.Count, "GameFontHighlightSmall", 11)
    ns.LookFont(t.Stop.Text, "GameFontHighlight", 13)
    ns.LookFont(t.Where, "GameFontNormalSmall", 11)
    ns.LookFont(t.XP, "GameFontNormalSmall", 11)
    ns.LookFont(t.Time, "GameFontNormalSmall", 11)
    ns.LookFont(t.Arrow, "GameFontNormalSmall", 10)
    t.Skip:ApplyLook()
    t.Close:ApplyLook()
    t.Cog.Icon:SetDesaturated(ellesmere)
end

--- Redraws the tracker in the look chosen in the settings.
function ns.ApplyTrackerLook()
    if tracker then
        applyLook(tracker)
        ns.UpdateTracker()
    end
end

local function create()
    local t = CreateFrame("Frame", "QuestHoardTracker", UIParent, "BackdropTemplate")
    t:SetSize(WIDTH, HEIGHT)
    t:SetFrameStrata("MEDIUM")
    t:SetClampedToScreen(true)
    t:SetMovable(true)
    t:EnableMouse(true)
    t:RegisterForDrag("LeftButton")
    t:SetScript("OnDragStart", function() t:StartMoving() end)
    t:SetScript("OnDragStop", function()
        t:StopMovingOrSizing()
        savePosition()
    end)

    local title = CreateFrame("Button", nil, t)
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetSize(150, 16)
    title.Text = title:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title.Text:SetPoint("LEFT")
    title.Text:SetText("Turn-in round")
    title:SetScript("OnClick", function() ns.ToggleWindow() end)
    t.Title = title

    local close = ns.LookButton(t, "UIPanelCloseButton", 22, 22)
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() ns.EndRound() end)
    t.Close = close

    local cog = CreateFrame("Button", nil, t)
    cog:SetSize(16, 16)
    cog:SetPoint("TOPRIGHT", -30, -6)
    cog.Icon = cog:CreateTexture(nil, "ARTWORK")
    cog.Icon:SetAllPoints()
    cog.Icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    cog.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    cog:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    cog:SetScript("OnClick", function() ns.OpenOptions() end)
    cog:SetScript("OnEnter", function()
        GameTooltip:SetOwner(cog, "ANCHOR_TOP")
        GameTooltip:SetText("QuestHoard settings")
        GameTooltip:Show()
    end)
    cog:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t.Cog = cog

    t.Count = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.Count:SetPoint("RIGHT", cog, "LEFT", -6, 0)

    local stop = CreateFrame("Button", nil, t)
    stop:SetPoint("TOPLEFT", 10, -28)
    stop:SetPoint("RIGHT", -86, 0)
    stop:SetHeight(18)
    stop.Text = stop:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    stop.Text:SetAllPoints(stop)
    stop.Text:SetJustifyH("LEFT")
    stop.Text:SetWordWrap(false)
    stop:SetScript("OnClick", function()
        local current = ns.state and ns.state.route.current
        if current then
            ns.PointAt(current)
        end
    end)
    t.Stop = stop

    local skip = ns.LookButton(t, "UIPanelButtonTemplate", 68, 22, "Skip")
    skip:SetPoint("TOPRIGHT", -10, -27)
    skip:SetScript("OnClick", function()
        local current = ns.state and ns.state.route.current
        if current then
            ns.SetSkipped(current.key, true)
        else
            ns.EndRound()
        end
    end)
    t.Skip = skip

    local function line(y)
        local fs = t:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", 10, y)
        fs:SetPoint("RIGHT", -10, 0)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        return fs
    end
    t.Where = line(-52)
    t.XP = line(-70)
    t.Time = line(-88)
    t.Arrow = line(-106)

    tracker = t
    applyLook(t)
    place()
end

local function openXP(route)
    local xp = 0
    for _, stop in ipairs(route.stops) do
        if not stop.skipped then
            xp = xp + stop.xp
        end
    end
    return xp
end

function ns.UpdateTracker()
    local active = QuestHoardDB and QuestHoardDB.round.active and QuestHoardSettings.tracker ~= false
    if not active then
        if tracker then
            tracker:Hide()
        end
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
        return
    end
    if not tracker then
        create()
    end
    tracker:Show()
    local state = ns.state
    if not state then
        return
    end
    local done, total = ns.Progress()
    tracker.Count:SetText(("%d/%d"):format(done, total))
    tracker.Arrow:SetText(arrowLine())
    local route, snap = state.route, state.snap
    local current = route.current
    if current then
        tracker.Stop.Text:SetText(QH.StopLabel(current))
        tracker.Where:SetText(whereLine(current))
        tracker.Time:SetText(timeLine(route, current))
        local open = openXP(route)
        local slots = current.slots == 0 and ""
            or (" - frees " .. current.slots .. " slot" .. (current.slots == 1 and "" or "s"))
        tracker.XP:SetText(("%s+%s XP - %s XP open (%s of a level)%s|r"):format(accent(),
            ns.Thousands(current.xp), ns.Thousands(open),
            ns.PctText(snap.xpMax > 0 and open * 100 / snap.xpMax or 0), slots))
        tracker.Skip:SetText("Skip")
    else
        local left = #route.stops > 0
        tracker.Stop.Text:SetText(left and "Only skipped or unknown stops left" or "Round done: all turned in")
        tracker.Where:SetText(left and (GREY .. "Open the list to take a skipped stop back.|r") or "")
        tracker.XP:SetText("")
        tracker.Time:SetText("")
        tracker.Skip:SetText("End")
    end
    -- As you move: the distance every second, the times every 5 seconds.
    if current and not ticker then
        local ticks = 0
        ticker = C_Timer.NewTicker(1, function()
            local cur = ns.state and ns.state.route.current
            if tracker:IsShown() and cur then
                tracker.Where:SetText(whereLine(cur))
                ticks = ticks + 1
                if ticks % 5 == 0 then
                    tracker.Time:SetText(timeLine(ns.state.route, cur))
                end
            end
        end)
    elseif not current and ticker then
        ticker:Cancel()
        ticker = nil
    end
end
