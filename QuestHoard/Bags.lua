-- QuestHoard/Bags.lua
-- The bag cleanup list: quest items you hold that no quest you can still do needs (QH.Cleanup), each with what to
-- do (sell, delete, bank) and why. Only advice: nothing is sold, deleted or moved for you. Opened from the list's
-- Bags button, /hoard bags and the settings; it refreshes while shown as your bags change.

local _, ns = ...
local QH = ns.QH

local WIDTH, HEIGHT = 520, 380
local ROW = 22
local HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local GREY = "|cff9d9d9d"
local ACTION = {
    sell = { label = "Sell", color = "|cffffd100" },
    delete = { label = "Delete", color = "|cffff6060" },
    bank = { label = "Bank", color = "|cff40c0ff" },
}

local frame
local rows = {}

local function money(copper)
    copper = copper or 0
    local fn = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    if fn then
        local ok, s = pcall(fn, copper)
        if ok and s then
            return s
        end
    end
    return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local function makeRow(parent, i)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(ROW)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
    r:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture(HIGHLIGHT)
    hl:SetBlendMode("ADD")
    hl:SetAllPoints(r)
    r.Icon = r:CreateTexture(nil, "ARTWORK")
    r.Icon:SetSize(18, 18)
    r.Icon:SetPoint("LEFT", 4, 0)
    r.Action = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.Action:SetPoint("RIGHT", -6, 0)
    r.Action:SetWidth(110)
    r.Action:SetJustifyH("RIGHT")
    r.Name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.Name:SetPoint("LEFT", r.Icon, "RIGHT", 6, 0)
    r.Name:SetWidth(200)
    r.Name:SetJustifyH("LEFT")
    r.Name:SetWordWrap(false)
    r.Reason = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.Reason:SetPoint("LEFT", r.Name, "RIGHT", 8, 0)
    r.Reason:SetPoint("RIGHT", r.Action, "LEFT", -8, 0)
    r.Reason:SetJustifyH("LEFT")
    r.Reason:SetWordWrap(false)
    r:SetScript("OnEnter", function(self)
        local e = self.entry
        if not e then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if e.link then
            GameTooltip:SetHyperlink(e.link)
        else
            GameTooltip:SetText(e.name or ("item " .. e.id))
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(ACTION[e.action].label .. ": " .. e.reason, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

local function applyLook(f)
    ns.LookBackdrop(f)
    ns.LookFont(f.Title, "GameFontNormal", 14)
    if ns.Look() == "ellesmere" then
        f.Title:SetTextColor(ns.Accent())
    else
        f.Title:SetTextColor(1, 0.82, 0)
    end
    ns.LookFont(f.Summary, "GameFontHighlight", 12)
    ns.LookFont(f.Empty, "GameFontDisable", 12)
    ns.LookFont(f.Hint, "GameFontDisableSmall", 10)
    f.Close:ApplyLook()
    for _, r in ipairs(rows) do
        ns.LookFont(r.Name, "GameFontHighlightSmall", 11)
        ns.LookFont(r.Reason, "GameFontDisableSmall", 10)
        ns.LookFont(r.Action, "GameFontHighlightSmall", 11)
    end
end

local function create()
    local f = CreateFrame("Frame", "QuestHoardBags", UIParent, "BackdropTemplate")
    f:SetSize(WIDTH, HEIGHT)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() f:StartMoving() end)
    f:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    f:SetPoint("CENTER", 260, 0)
    f:Hide()
    table.insert(UISpecialFrames, "QuestHoardBags") -- Escape closes it

    f.Title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.Title:SetPoint("TOPLEFT", 12, -10)
    f.Title:SetText("Bag cleanup: quest items you're done with")
    f.Close = ns.LookButton(f, "UIPanelCloseButton", 22, 22)
    f.Close:SetPoint("TOPRIGHT", -3, -3)
    f.Close:SetScript("OnClick", function() f:Hide() end)

    f.Summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.Summary:SetPoint("TOPLEFT", 12, -32)
    f.Summary:SetPoint("RIGHT", -12, 0)
    f.Summary:SetJustifyH("LEFT")

    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -56)
    scroll:SetPoint("BOTTOMRIGHT", -32, 30)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(WIDTH - 44, 1)
    scroll:SetScrollChild(child)
    f.Child = child

    f.Empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.Empty:SetPoint("CENTER")
    f.Empty:SetWidth(WIDTH - 60)

    f.Hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.Hint:SetPoint("BOTTOMLEFT", 12, 10)
    f.Hint:SetPoint("RIGHT", -12, 0)
    f.Hint:SetJustifyH("LEFT")
    f.Hint:SetText("Advice only: nothing is sold, deleted or moved for you. Hover an item for why.")

    f:SetScript("OnShow", function() ns.UpdateBags() end)
    f:RegisterEvent("BAG_UPDATE_DELAYED")
    f:RegisterEvent("QUEST_TURNED_IN")
    f:SetScript("OnEvent", function()
        if f:IsShown() then
            ns.UpdateBags()
        end
    end)
    frame = f
    applyLook(f)
end

function ns.UpdateBags()
    if not (frame and frame:IsShown()) then
        return
    end
    local list, why = QH.Cleanup(QH.ScanBags())
    for i, e in ipairs(list or {}) do
        local r = rows[i]
        if not r then
            r = makeRow(frame.Child, i)
            rows[i] = r
            applyLook(frame)
        end
        r.entry = e
        local icon = C_Item and C_Item.GetItemIconByID and QH.Readable(C_Item.GetItemIconByID(e.id))
        r.Icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        r.Name:SetText((e.link or e.name or ("item " .. e.id)) .. (e.count > 1 and (" x" .. e.count) or ""))
        r.Reason:SetText(GREY .. e.reason .. "|r")
        local a = ACTION[e.action]
        local price = e.action == "sell" and e.price and e.price > 0 and (" " .. money(e.price * e.count)) or ""
        r.Action:SetText(a.color .. a.label .. "|r" .. price)
        r:Show()
    end
    for i = #(list or {}) + 1, #rows do
        rows[i]:Hide()
        rows[i].entry = nil
    end
    frame.Child:SetHeight(math.max(1, #(list or {}) * ROW))
    if not list then
        frame.Summary:SetText("")
        frame.Empty:SetText("Bag cleanup " .. why .. ".")
        frame.Empty:Show()
        return
    end
    frame.Empty:SetShown(#list == 0)
    frame.Empty:SetText("No quest item in your bags is done with.")
    local counts, value = { sell = 0, delete = 0, bank = 0 }, 0
    for _, e in ipairs(list) do
        counts[e.action] = counts[e.action] + 1
        if e.action == "sell" then
            value = value + (e.price or 0) * e.count
        end
    end
    frame.Summary:SetText(("Frees %d bag slot%s: %d to sell (%s), %d to delete, %d to bank."):format(
        QH.CleanupSlots(list), QH.CleanupSlots(list) == 1 and "" or "s", counts.sell, money(value), counts.delete,
        counts.bank))
end

function ns.ToggleBags()
    if not frame then
        create()
    end
    frame:SetShown(not frame:IsShown())
end

--- Redraws the cleanup list in the look chosen in the settings.
function ns.ApplyBagsLook()
    if frame then
        applyLook(frame)
    end
end
