-- QuestHoard/Look.lua
-- How QuestHoard's frames look: the game's own (tooltip border, red buttons), or EllesmereUI's when it's installed
-- (flat dark panel, 1px border, its font and accent colour), chosen in the settings (QuestHoardSettings.look: "auto",
-- "blizzard" or "ellesmere"; auto is EllesmereUI's look when it's installed). EllesmereUI is only read: its public
-- getters (GetFontPath, GetTooltipBg, ELLESMERE_GREEN...), every call guarded.

local _, ns = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local FALLBACK_FONT = "Fonts\\FRIZQT__.TTF"

local function eui()
    return type(EllesmereUI) == "table" and EllesmereUI or nil
end

function ns.EllesmereInstalled()
    return eui() ~= nil
end

--- "ellesmere" or "blizzard": the look the frames use now.
function ns.Look()
    local want = QuestHoardSettings and QuestHoardSettings.look or "auto"
    if want == "blizzard" or not eui() then
        return "blizzard"
    end
    return "ellesmere"
end

--- EllesmereUI's accent colour (its theme's, or the one you picked): r, g, b.
function ns.Accent()
    local E = eui()
    local c = E and E.ELLESMERE_GREEN
    if type(c) == "table" and type(c.r) == "number" then
        return c.r, c.g, c.b
    end
    return 12 / 255, 210 / 255, 157 / 255
end

--- The accent as a chat colour code: "|cff0cd29d".
function ns.AccentCode()
    local r, g, b = ns.Accent()
    return ("|cff%02x%02x%02x"):format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end

local function call(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then
        return a, b, c, d, e
    end
    return nil
end

local function euiFont()
    local E = eui()
    local path = E and call(E.GetFontPath) or FALLBACK_FONT
    local flags = E and call(E.GetFontOutlineFlag) or ""
    return path, flags
end

--- Gives a font string its look: EllesmereUI's font at `size`, or the game's font object `template`.
function ns.LookFont(fs, template, size)
    if ns.Look() == "ellesmere" then
        local path, flags = euiFont()
        if not fs:SetFont(path, size, flags) then
            fs:SetFont(FALLBACK_FONT, size, "")
        end
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 0.8)
    else
        fs:SetFontObject(template)
    end
end

--- Gives a BackdropTemplate frame its look: the tooltip border, or a flat panel with a 1px border.
function ns.LookBackdrop(frame)
    if not frame.SetBackdrop then
        return
    end
    if ns.Look() == "ellesmere" then
        local E = eui()
        local r, g, b, a = call(E.GetTooltipBg)
        local br, bg, bb, ba, size = call(E.GetTooltipBorder)
        frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = size or 1 })
        frame:SetBackdropColor(r or 0.07, g or 0.06, b or 0.05, a or 0.9)
        frame:SetBackdropBorderColor(br or 1, bg or 1, bb or 1, ba or 0.1)
    else
        frame:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(0, 0, 0, 0.75)
        frame:SetBackdropBorderColor(0.6, 0.5, 0.3, 1)
    end
end

-- A flat EllesmereUI-style button: dark fill, 1px border that takes the accent on hover.
local function flatButton(parent, w, h)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, h)
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    local E = eui()
    b:SetBackdropColor(E and E.BTN_BG_R or 0.089, E and E.BTN_BG_G or 0.08, E and E.BTN_BG_B or 0.072, 0.95)
    b:SetBackdropBorderColor(1, 1, 1, 0.15)
    b.Label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.Label:SetPoint("CENTER")
    b:SetScript("OnEnter", function()
        b:SetBackdropBorderColor(ns.Accent())
    end)
    b:SetScript("OnLeave", function()
        b:SetBackdropBorderColor(1, 1, 1, 0.15)
    end)
    return b
end

--- A button with both looks: the game's (`template`, e.g. "UIPanelButtonTemplate") and a flat one, the one
-- matching the look shown. Returns a handle: :SetText(text), :SetScript("OnClick", fn), :SetPoint(...),
-- :ApplyLook(). `text` nil with a close template gives a close button ("x" in the flat look).
function ns.LookButton(parent, template, w, h, text)
    local blizz = CreateFrame("Button", nil, parent, template)
    blizz:SetSize(w, h)
    local flat = flatButton(parent, w, h)
    local handle = { blizz = blizz, flat = flat, text = text }
    function handle:SetText(s)
        self.text = s
        if s then
            blizz:SetText(s)
        end
        flat.Label:SetText(s or "x")
    end
    function handle:SetScript(what, fn)
        blizz:SetScript(what, fn)
        flat:SetScript(what, fn)
    end
    function handle:SetPoint(...)
        blizz:SetPoint(...)
        flat:SetPoint(...)
    end
    function handle:ApplyLook()
        local ellesmere = ns.Look() == "ellesmere"
        blizz:SetShown(not ellesmere)
        flat:SetShown(ellesmere)
        if ellesmere then
            ns.LookFont(flat.Label, "GameFontNormal", 12)
            flat.Label:SetTextColor(ns.Accent())
        end
    end
    handle:SetText(text)
    return handle
end
