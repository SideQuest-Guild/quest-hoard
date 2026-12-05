-- QuestHoard/Window.lua
-- The list: totals at the top, then every ready quest, in round order (by turn-in stop, least travel first) or by
-- XP. Click a quest to point the arrow at its turn-in, right-click to skip its stop, tick Defer to hold it back.

local _, ns = ...
local QH = ns.QH

local WIDTH, HEIGHT = 760, 500
local ROW = 22
local PORTRAIT = "Interface\\Icons\\INV_Misc_Bag_10"
local HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local GREY, GOLD, GREEN, PURPLE = "|cff9d9d9d", "|cffffd100", "|cff40ff40", "|cffb48cff"

local window
local rows = {}

--- 12345 -> "12,345".
function ns.Thousands(n)
    local s = tostring(math.floor((n or 0) + 0.5))
    local out
    repeat
        s, out = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
    until out == 0
    return s
end

local function pctText(p)
    if p >= 10 then
        return ("%d%%"):format(math.floor(p + 0.5))
    end
    return ("%.1f%%"):format(p)
end
ns.PctText = pctText

function ns.WindowShown()
    return window ~= nil and window:IsShown()
end

local function savePosition()
    local point, _, rel, x, y = window:GetPoint(1)
    QuestHoardDB.pos = { point, rel, x, y }
end

local function place()
    window:ClearAllPoints()
    local p = QuestHoardDB.pos
    if p then
        window:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        window:SetPoint("CENTER")
    end
end

--- Puts the window back where it starts (the settings' Reset).
function ns.ResetWindow()
    QuestHoardDB.pos = nil
    if window then
        place()
    end
end

local function itemLabel(id)
    local name = C_Item and C_Item.GetItemNameByID and QH.Readable(C_Item.GetItemNameByID(id))
    return name or ("item " .. id)
end

local function showTooltip(row)
    local q = row.quest
    if not q then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(q.title, 1, 0.82, 0)
    local stop = q.stop
    if stop and stop.map then
        GameTooltip:AddLine("Turn in: " .. (stop.name or "?") .. ", " .. QH.StopWhere(stop), 1, 1, 1)
        GameTooltip:AddLine("Where from: " .. stop.source .. "'s quest database", 0.6, 0.6, 0.6)
        if stop.via then
            GameTooltip:AddLine("Quickest: " .. QH.ViaText(stop.via), 0.7, 0.55, 1)
        end
        if stop.travel then
            GameTooltip:AddLine(("About %d min to get there on the round"):format(math.ceil(stop.travel / 60)),
                0.6, 0.6, 0.6)
        end
    elseif not q.deferred then
        GameTooltip:AddLine("No quest database knows where this is turned in.", 0.6, 0.6, 0.6)
    end
    if q.zone then
        GameTooltip:AddLine("Quest log: " .. q.zone, 0.6, 0.6, 0.6)
    end
    GameTooltip:AddLine(" ")
    if q.xpKnown then
        local xp = ns.Thousands(q.xp) .. " (" .. pctText(q.pct) .. " of a level)"
        GameTooltip:AddDoubleLine("XP", xp, 1, 1, 1, 1, 1, 1)
    else
        GameTooltip:AddLine("XP still loading from the server.", 0.6, 0.6, 0.6)
    end
    local any = false
    for id, n in pairs(q.removals) do
        if not any then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Taken from your bags:", 1, 0.82, 0)
            any = true
        end
        GameTooltip:AddDoubleLine(itemLabel(id), n == math.huge and "all" or ("x" .. n), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    if q.deferred then
        GameTooltip:AddLine("Deferred: out of the round and the Ready totals.", 0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine("Click: arrow to the turn-in. Right-click: skip (or unskip) this stop. "
            .. "Tick Defer to hold it back.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

-- Drag a quest's row to move its stop in the round (round order only). While dragging, the row under the cursor
-- shows a line where the stop will land: above it when moving up, below it when moving down.
local dragging -- { key, from (index in the round) } while a row is dragged

local function stopIndex(key)
    for i, stop in ipairs(ns.state and ns.state.route.stops or {}) do
        if stop.key == key then
            return i
        end
    end
end

local function rowUnderCursor()
    for _, r in ipairs(rows) do
        if r:IsShown() and r.quest and r:IsMouseOver() then
            return r
        end
    end
end

-- The stop a drop on row `r` lands before (nil: the end), or false when it can't land there.
local function dropBefore(r)
    local stop = r and r.quest and not r.quest.deferred and r.quest.stop
    local to = stop and stop.map and not stop.skipped and stopIndex(stop.key)
    if not (to and dragging) or stop.key == dragging.key then
        return false
    end
    if to < dragging.from then
        return stop.key
    end
    local after = ns.state.route.stops[to + 1]
    return after and after.map and not after.skipped and after.key or nil
end

local function showDropLine()
    for _, r in ipairs(rows) do
        r.Drop:Hide()
    end
    local r = rowUnderCursor()
    if r and dropBefore(r) ~= false then
        r.Drop:ClearAllPoints()
        local up = stopIndex(r.quest.stop.key) < dragging.from
        r.Drop:SetPoint(up and "TOPLEFT" or "BOTTOMLEFT")
        r.Drop:SetPoint(up and "TOPRIGHT" or "BOTTOMRIGHT")
        r.Drop:Show()
    end
end

local function makeRow(parent, i)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(ROW)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
    r:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture(HIGHLIGHT)
    hl:SetBlendMode("ADD")
    hl:SetAllPoints(r)
    r.Current = r:CreateTexture(nil, "BACKGROUND")
    r.Current:SetAllPoints(r)
    r.Current:SetColorTexture(1, 0.82, 0, 0.18)
    r.Drop = r:CreateTexture(nil, "OVERLAY")
    r.Drop:SetHeight(2)
    r.Drop:SetColorTexture(0.7, 0.55, 1, 1)
    r.Drop:Hide()
    r:RegisterForDrag("LeftButton")
    r:SetScript("OnDragStart", function(self)
        local stop = self.quest and not self.quest.deferred and self.quest.stop
        if QuestHoardSettings.order == "xp" or not (stop and stop.map and not stop.skipped) then
            return
        end
        dragging = { key = stop.key, from = stopIndex(stop.key) }
        GameTooltip:Hide()
        window:SetScript("OnUpdate", showDropLine)
    end)
    r:SetScript("OnDragStop", function()
        if not dragging then
            return
        end
        window:SetScript("OnUpdate", nil)
        for _, row in ipairs(rows) do
            row.Drop:Hide()
        end
        local before = dropBefore(rowUnderCursor())
        local key = dragging.key
        dragging = nil
        if before ~= false then
            ns.MoveStop(key, before)
        end
    end)

    r.Defer = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
    r.Defer:SetSize(22, 22)
    r.Defer:SetPoint("LEFT", 2, 0)
    r.Defer:SetScript("OnClick", function(self)
        if r.quest then
            ns.SetDeferred(r.quest.id, self:GetChecked() and true or false)
        end
    end)

    r.Slots = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.Slots:SetPoint("RIGHT", -6, 0)
    r.Slots:SetWidth(36)
    r.Slots:SetJustifyH("RIGHT")
    r.Pct = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.Pct:SetPoint("RIGHT", r.Slots, "LEFT", -6, 0)
    r.Pct:SetWidth(50)
    r.Pct:SetJustifyH("RIGHT")
    r.XP = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.XP:SetPoint("RIGHT", r.Pct, "LEFT", -6, 0)
    r.XP:SetWidth(60)
    r.XP:SetJustifyH("RIGHT")
    r.Where = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.Where:SetPoint("RIGHT", r.XP, "LEFT", -10, 0)
    r.Where:SetWidth(190)
    r.Where:SetJustifyH("LEFT")
    r.Where:SetWordWrap(false)
    r.Title = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.Title:SetPoint("LEFT", r.Defer, "RIGHT", 4, 0)
    r.Title:SetPoint("RIGHT", r.Where, "LEFT", -8, 0)
    r.Title:SetJustifyH("LEFT")
    r.Title:SetWordWrap(false)

    r:SetScript("OnClick", function(self, button)
        local stop = self.quest and self.quest.stop
        if not stop then
            return
        end
        if button == "RightButton" then
            ns.SetSkipped(stop.key, not stop.skipped)
        else
            ns.PointAt(stop)
        end
    end)
    r:SetScript("OnEnter", showTooltip)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

local function header(parent, text, justify, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetText(text)
    fs:SetWidth(width)
    fs:SetJustifyH(justify)
    return fs
end

local function button(parent, text, width)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    return b
end

local function create()
    local w = CreateFrame("Frame", "QuestHoardWindow", UIParent, "PortraitFrameTemplate")
    w:SetSize(WIDTH, HEIGHT)
    w:SetFrameStrata("HIGH")
    w:SetToplevel(true)
    w:SetMovable(true)
    w:SetClampedToScreen(true)
    w:EnableMouse(true)
    w:Hide()
    w:SetTitle("QuestHoard")
    if w.SetPortraitToAsset then
        w:SetPortraitToAsset(PORTRAIT)
    end
    local drag = w.TitleContainer or w
    drag:EnableMouse(true)
    drag:SetScript("OnMouseDown", function() w:StartMoving() end)
    drag:SetScript("OnMouseUp", function()
        w:StopMovingOrSizing()
        savePosition()
    end)
    table.insert(UISpecialFrames, "QuestHoardWindow") -- Escape closes it
    w:SetScript("OnShow", function() ns.Refresh() end)

    -- Top: the totals.
    w.Now = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.Now:SetPoint("TOPLEFT", 64, -34)
    w.Now:SetPoint("RIGHT", -16, 0)
    w.Now:SetJustifyH("LEFT")
    w.Deferred = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.Deferred:SetPoint("TOPLEFT", w.Now, "BOTTOMLEFT", 0, -4)
    w.Deferred:SetPoint("RIGHT", -16, 0)
    w.Deferred:SetJustifyH("LEFT")
    w.All = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.All:SetPoint("TOPLEFT", w.Deferred, "BOTTOMLEFT", 0, -4)
    w.All:SetPoint("RIGHT", -16, 0)
    w.All:SetJustifyH("LEFT")

    -- Middle: the quests.
    local list = CreateFrame("Frame", nil, w, "InsetFrameTemplate")
    list:SetPoint("TOPLEFT", 12, -112)
    list:SetPoint("BOTTOMRIGHT", -12, 58)
    local shade = list:CreateTexture(nil, "BACKGROUND", nil, 1)
    shade:SetAllPoints(list)
    shade:SetColorTexture(0, 0, 0, 0.35)

    local cols = CreateFrame("Frame", nil, w)
    cols:SetPoint("BOTTOMLEFT", list, "TOPLEFT", 4, 2)
    cols:SetPoint("RIGHT", list, "RIGHT", -30, 0)
    cols:SetHeight(14)
    local hSlots = header(cols, "Slots", "RIGHT", 36)
    hSlots:SetPoint("RIGHT", -6, 0)
    local hPct = header(cols, "% level", "RIGHT", 50)
    hPct:SetPoint("RIGHT", hSlots, "LEFT", -6, 0)
    local hXP = header(cols, "XP", "RIGHT", 60)
    hXP:SetPoint("RIGHT", hPct, "LEFT", -6, 0)
    local hWhere = header(cols, "Turn in at", "LEFT", 190)
    hWhere:SetPoint("RIGHT", hXP, "LEFT", -10, 0)
    local hQuest = header(cols, "Defer  Stop - Quest", "LEFT", 240)
    hQuest:SetPoint("LEFT", 2, 0)

    local scroll = CreateFrame("ScrollFrame", nil, list, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -6)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(WIDTH - 24 - 34, 1)
    scroll:SetScrollChild(child)
    w.ListChild = child

    w.Empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    w.Empty:SetPoint("CENTER")
    w.Empty:SetWidth(360)
    w.Empty:SetText("No quest in your log is ready to turn in.")

    -- Bottom: hints, status and buttons.
    w.Hint = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    w.Hint:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 6, -6)
    w.Hint:SetText("Click: arrow  -  Right-click: skip  -  Drag: reorder  -  Box: defer")
    w.Status = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    w.Status:SetPoint("TOPRIGHT", list, "BOTTOMRIGHT", -6, -6)
    w.Status:SetJustifyH("RIGHT")

    local close = button(w, CLOSE or "Close", 80)
    close:SetPoint("BOTTOMRIGHT", -12, 8)
    close:SetScript("OnClick", function() w:Hide() end)
    local settings = button(w, "Settings", 80)
    settings:SetPoint("RIGHT", close, "LEFT", -4, 0)
    settings:SetScript("OnClick", function() ns.OpenOptions() end)
    local clear = button(w, "Clear defers", 96)
    clear:SetPoint("RIGHT", settings, "LEFT", -4, 0)
    clear:SetScript("OnClick", function() ns.ClearDeferred() end)
    w.Clear = clear
    local order = button(w, "Order: round", 100)
    order:SetPoint("BOTTOMLEFT", 12, 8)
    order:SetScript("OnClick", function()
        QuestHoardSettings.order = QuestHoardSettings.order == "xp" and "round" or "xp"
        ns.UpdateWindow()
    end)
    w.Order = order
    local start = button(w, "Start round", 100)
    start:SetPoint("LEFT", order, "RIGHT", 4, 0)
    start:SetScript("OnClick", function()
        if QuestHoardDB.round.active then
            ns.EndRound()
        else
            ns.StartRound()
        end
    end)
    w.Start = start
    local bags = button(w, "Bag cleanup", 90)
    bags:SetPoint("LEFT", start, "RIGHT", 4, 0)
    bags:SetScript("OnClick", function() ns.ToggleBags() end)
    local auto = CreateFrame("CheckButton", nil, w, "UICheckButtonTemplate")
    auto:SetSize(24, 24)
    auto:SetPoint("LEFT", bags, "RIGHT", 6, 0)
    auto.Label = auto:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    auto.Label:SetPoint("LEFT", auto, "RIGHT", 0, 1)
    auto.Label:SetText("Auto")
    auto:SetScript("OnClick", function(self)
        QuestHoardSettings.auto = self:GetChecked() and true or false
        ns.Refresh()
    end)
    auto:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Auto round")
        GameTooltip:AddLine("A round runs by itself while a quest is ready to turn in, with the arrow on the next "
            .. "stop, and ends once they're all in.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    auto:SetScript("OnLeave", function() GameTooltip:Hide() end)
    w.Auto = auto
    local reset = button(w, "Reset order", 86)
    reset:SetPoint("LEFT", auto.Label, "RIGHT", 6, -1)
    reset:SetScript("OnClick", function() ns.ResetOrder() end)
    w.ResetOrder = reset
    window = w
    place()
end

local function totalLine(label, t, snap, withAfter)
    if t.count == 0 then
        return label .. ": " .. GREY .. "none|r"
    end
    local s = ("%s: %d quest%s, %s XP, %s%s|r of level %d"):format(label, t.count, t.count == 1 and "" or "s",
        ns.Thousands(t.xp), GOLD, pctText(t.pct), snap.level)
    if withAfter and not snap.atMax then
        local after = QH.After(snap, t.xp)
        if after >= 100 then
            s = s .. (" %s(ding: about %s into %d)|r"):format(GREEN, pctText(after - 100), snap.level + 1)
        else
            s = s .. (" (to %s)"):format(pctText(after))
        end
    end
    return s .. (", frees %d bag slot%s"):format(t.slots, t.slots == 1 and "" or "s")
end

-- The rows in the order shown: { quest, number (the stop's place in the round), current }.
local function ordered(state)
    local out = {}
    if QuestHoardSettings.order == "xp" then
        for _, q in ipairs(state.snap.quests) do
            out[#out + 1] = { quest = q, current = q.stop ~= nil and q.stop == state.route.current }
        end
        return out
    end
    for n, stop in ipairs(state.route.stops) do
        for _, q in ipairs(stop.quests) do
            out[#out + 1] = { quest = q, number = n, current = stop == state.route.current }
        end
    end
    for _, q in ipairs(state.snap.quests) do
        if q.deferred then
            out[#out + 1] = { quest = q }
        end
    end
    return out
end

local function whereText(q)
    local stop = q.stop
    if q.deferred then
        return GREY .. "deferred|r"
    elseif stop and stop.indoors then
        return GREY .. "inside a dungeon|r"
    elseif not stop or not stop.map then
        return GREY .. (q.zone and (q.zone .. " (no spot)") or "no spot") .. "|r"
    elseif stop.skipped then
        return GREY .. "skipped - " .. QH.StopWhere(stop) .. "|r"
    elseif stop.via and stop.via.hearth then
        return PURPLE .. "hearth|r - " .. QH.StopWhere(stop)
    elseif stop.via then
        return PURPLE .. "portal " .. stop.via.name .. "|r - " .. QH.StopWhere(stop)
    end
    return QH.StopWhere(stop)
end

function ns.UpdateWindow()
    if not (window and window:IsShown() and ns.state) then
        return
    end
    local snap, route = ns.state.snap, ns.state.route
    local active = QuestHoardDB.round.active
    if snap.atMax then
        window.Now:SetText(("Level %d: quests pay no XP at the cap. Ready: %d, frees %d bag slots.")
            :format(snap.level, snap.all.count, snap.all.slots))
    elseif active then
        local done, total = ns.Progress()
        window.Now:SetText(("%sRound: %d/%d done|r  -  %s"):format(PURPLE, done, total,
            totalLine("ready", snap.now, snap, true)))
    else
        window.Now:SetText(totalLine("Ready now", snap.now, snap, true))
    end
    window.Deferred:SetText(totalLine("Deferred", snap.deferred, snap, false))
    window.All:SetText(totalLine("Everything", snap.all, snap, true)
        .. ("  %s(%d free now)|r"):format(GREY, snap.free))

    local list = ordered(ns.state)
    for i, entry in ipairs(list) do
        local q = entry.quest
        local r = rows[i] or makeRow(window.ListChild, i)
        rows[i] = r
        r.quest = q
        r.Defer:SetChecked(q.deferred)
        local number = entry.number and (entry.number .. ". ") or ""
        local npc = q.stop and q.stop.name and (q.stop.name .. " - ") or ""
        local level = q.level and (" [" .. q.level .. "]") or ""
        r.Title:SetText(number .. npc .. q.title .. level)
        local dim = q.deferred or (q.stop and q.stop.skipped)
        r.Title:SetFontObject(dim and "GameFontDisable" or "GameFontNormal")
        r.Where:SetText(whereText(q))
        r.XP:SetText(q.xpKnown and (PURPLE .. "+" .. ns.Thousands(q.xp) .. "|r") or (GREY .. "...|r"))
        r.Pct:SetText(q.xpKnown and pctText(q.pct) or "")
        r.Slots:SetText(q.slots > 0 and tostring(q.slots) or (GREY .. "0|r"))
        r.Current:SetShown(active and entry.current)
        r:SetAlpha(dim and 0.6 or 1)
        r:Show()
    end
    for i = #list + 1, #rows do
        rows[i]:Hide()
        rows[i].quest = nil
    end
    window.ListChild:SetHeight(math.max(#list * ROW, 1))
    window.Empty:SetShown(#list == 0)
    window.Clear:SetEnabled(snap.deferred.count > 0)
    window.Order:SetText(QuestHoardSettings.order == "xp" and "Order: XP" or "Order: round")
    window.Start:SetText(active and "End round" or "Start round")
    window.Start:SetEnabled(active or #route.stops > 0)
    window.Auto:SetChecked(QuestHoardSettings.auto ~= false)
    window.ResetOrder:SetShown(QuestHoardDB.manual ~= nil)

    local status = {}
    if snap.all.unknown > 0 then
        status[#status + 1] = snap.all.unknown .. " quest XP loading"
    end
    local a = ns.arrowState
    status[#status + 1] = a and (a.arrow and ("Arrow: " .. a.arrow) or "|cffff6060No arrow|r")
        or ("Arrow: " .. QH.ArrowName())
    status[#status + 1] = QH.SourceStatus()
    window.Status:SetText(table.concat(status, "  -  "))
end

function ns.ToggleWindow()
    if not window then
        create()
    end
    window:SetShown(not window:IsShown())
end
