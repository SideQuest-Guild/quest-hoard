-- QuestHoard/QuestHoard.lua
-- Saved data, the round's state, events, slash commands and chat output.
--
-- QuestHoardDB (per character): deferred = { [questID] = true }, round = { active, done, total, skipped =
-- { [stop key] = true } }, tracker position, window position, dragged order, minimap button. QuestHoardSettings
-- (account-wide): the settings page (`ns.SETTING_KEYS`). A round runs from Start to End: while it runs the
-- tracker shows the next stop and the arrow follows it.

local _, ns = ...
local QH = ns.QH

local function say(msg)
    print("|cffffd100QuestHoard:|r " .. msg)
end
ns.Say = say

--- The last build: { snap = QH.Build, route = QH.Plan } (nil before the first).
ns.state = nil
local pointedKey -- the stop an arrow last took
local inRound = {} -- questID -> true for the quests on the round at the last build

--- What the arrow did last: { arrow = name } when one took the stop, { why = "..." } when none did, nil when it
-- has nothing to do (no round, or the round's arrow is off). The tracker and the window show it.
ns.arrowState = nil

local function round()
    return QuestHoardDB.round
end

local function point(stop)
    local arrow, why = QH.PointArrow(stop)
    if arrow then
        pointedKey = stop.key
    end
    ns.arrowState = { arrow = arrow, why = why, key = stop.key }
    return arrow, why
end

-- The arrow follows the round's current stop; it's pointed again only when the stop changes, or when no arrow
-- took it before (a database or Polestar still loading).
local function followArrow(route)
    if not (round().active and QuestHoardSettings.autoArrow ~= false) then
        return
    end
    local current = route.current
    if current and current.key ~= pointedKey then
        point(current)
    elseif not current then
        if pointedKey then
            pointedKey = nil
            QH.ClearArrow()
        end
        ns.arrowState = #route.stops > 0 and { why = "no stop with a known spot" } or nil
    end
end

local retries = 0 -- tries left to place the round while a database or arrow is still loading
local retrying = false

--- QH.Plan's options from the settings and the round: skips, your dragged order, portals and hearth.
function ns.PlanOptions()
    return { skipped = round().skipped, order = QuestHoardDB.manual, noPortals = QuestHoardSettings.portals == false,
        noHearth = QuestHoardSettings.hearth == false }
end

-- Auto mode (on unless switched off): a round runs by itself while a quest is ready to turn in and ends once
-- they're all in. Ending one yourself holds it off until a quest you weren't holding becomes ready.
local function autoRound(route)
    if QuestHoardSettings.auto == false then
        return
    end
    local r = round()
    if r.active then
        if #route.stops == 0 then
            r.active, pointedKey, ns.arrowState = false, nil, nil
            QH.ClearArrow()
        end
        return
    end
    local fresh = false
    for _, stop in ipairs(route.stops) do
        for _, q in ipairs(stop.quests) do
            fresh = fresh or not (r.dismissed or {})[q.id]
        end
    end
    if fresh and route.current then
        r.active, r.done, r.skipped, r.dismissed = true, 0, {}, nil
        pointedKey, retries = nil, 20
    end
end

--- Builds the list and the round again and redraws what's shown.
function ns.Refresh()
    if not QuestHoardDB then
        return
    end
    if not (round().active or ns.WindowShown() or QuestHoardSettings.auto ~= false) then
        return
    end
    local snap = QH.Build(QuestHoardDB.deferred)
    local route = QH.Plan(snap, ns.PlanOptions())
    ns.state = { snap = snap, route = route }
    autoRound(route)
    wipe(inRound)
    local unplaced = false
    for _, stop in ipairs(route.stops) do
        unplaced = unplaced or not stop.map
        for _, q in ipairs(stop.quests) do
            inRound[q.id] = true
        end
    end
    followArrow(route)
    ns.UpdateWindow()
    ns.UpdateTracker()
    -- A quest database or Polestar still loading after login: try again shortly (up to a minute), with no event
    -- to wait for.
    local loading = (unplaced and QH.SourcesLoading()) or (ns.arrowState and not ns.arrowState.arrow)
    if round().active and loading and not retrying and retries > 0 then
        retrying, retries = true, retries - 1
        C_Timer.After(3, function()
            retrying = false
            ns.Refresh()
        end)
    end
end

-- Many events come in bursts (a turn-in fires quest, bag and XP events together): rebuild once, a moment later.
local pending = false
local function refreshSoon()
    if pending then
        return
    end
    pending = true
    C_Timer.After(0.2, function()
        pending = false
        ns.Refresh()
    end)
end
ns.RefreshSoon = refreshSoon

--- Defer a quest (true) or take it back into the round and the Ready totals (false).
function ns.SetDeferred(questID, on)
    QuestHoardDB.deferred[questID] = on or nil
    ns.Refresh()
end

function ns.ClearDeferred()
    wipe(QuestHoardDB.deferred)
    ns.Refresh()
end

--- Skip a stop for this round (true), or take it back (false).
function ns.SetSkipped(key, on)
    round().skipped[key] = on or nil
    ns.Refresh()
end

--- Moves stop `key` to just before stop `before` (nil: to the end of your order) and keeps the round in that
-- order from now on: every stop shown, in the order shown, becomes your order. ns.ResetOrder goes back to the
-- quickest order.
function ns.MoveStop(key, before)
    local keys = {}
    for _, stop in ipairs(ns.state and ns.state.route.stops or {}) do
        if stop.key ~= key and not stop.skipped and stop.map then
            if stop.key == before then
                keys[#keys + 1] = key
            end
            keys[#keys + 1] = stop.key
        end
    end
    if not before or before == key then
        keys[#keys + 1] = key
    end
    QuestHoardDB.manual = keys
    ns.Refresh()
end

function ns.ResetOrder()
    QuestHoardDB.manual = nil
    ns.Refresh()
end

--- Points the arrow at a stop now (a click); the round's arrow moves on from there by itself.
function ns.PointAt(stop)
    local arrow, why = point(stop)
    if arrow then
        say("arrow (" .. arrow .. ") on " .. QH.StopLabel(stop) .. ".")
    else
        say("no arrow took " .. QH.StopLabel(stop) .. ": " .. ns.WhyText(why) .. ".")
    end
    ns.UpdateTracker()
    ns.UpdateWindow()
end

--- Why no arrow took a stop, in words: "no database knows where it is (Polestar: not loaded, ...)".
function ns.WhyText(why)
    if why == "no spot" or why == "no stop with a known spot" then
        return "no quest database knows where it is turned in (" .. QH.SourceStatus() .. ")"
    end
    return why or "?"
end

function ns.StartRound()
    local r = round()
    r.active, r.done, r.skipped, r.dismissed = true, 0, {}, nil
    pointedKey, retries = nil, 20
    ns.Refresh()
    local route = ns.state and ns.state.route
    local current = route and route.current
    if not (route and #route.stops > 0) then
        say("round started, but no quest in your log is ready to turn in.")
    elseif current then
        local a = ns.arrowState
        say(("round started: %d stops. First: %s, %s. Arrow: %s."):format(#route.stops, QH.StopLabel(current),
            QH.StopWhere(current) or "?", a and (a.arrow or ("none, " .. ns.WhyText(a.why)))
                or "off in the settings"))
    else
        say("round started, but " .. ns.WhyText("no spot") .. ".")
    end
end

function ns.EndRound()
    local r = round()
    r.active = false
    -- Auto mode: what's ready now stays held off until something new is ready.
    r.dismissed = {}
    for _, stop in ipairs(ns.state and ns.state.route.stops or {}) do
        for _, q in ipairs(stop.quests) do
            r.dismissed[q.id] = true
        end
    end
    pointedKey = nil
    ns.arrowState = nil
    QH.ClearArrow()
    ns.Refresh()
    ns.UpdateWindow()
    ns.UpdateTracker()
end

--- The round's progress: done, total (quests turned in since Start, and those plus the ones still on it).
function ns.Progress()
    local r = round()
    local open = 0
    for _ in pairs(inRound) do
        open = open + 1
    end
    return r.done or 0, (r.done or 0) + open
end

local function printList()
    local snap = QH.Build(QuestHoardDB.deferred)
    if #snap.quests == 0 then
        say("no quest in your log is ready to turn in.")
        return
    end
    local function plural(n, word)
        return n .. " " .. word .. (n == 1 and "" or "s")
    end
    for _, q in ipairs(snap.quests) do
        local xp = q.xpKnown and (ns.Thousands(q.xp) .. " XP (" .. ns.PctText(q.pct) .. ")") or "XP loading"
        say(("%s%s: %s, %s"):format(q.deferred and "[deferred] " or "", q.title, xp, plural(q.slots, "slot")))
    end
    local t = snap.now
    say(("ready now: %s, %s XP = %s of level %d, frees %s (%d free now)."):format(plural(t.count, "quest"),
        ns.Thousands(t.xp), ns.PctText(t.pct), snap.level, plural(t.slots, "slot"), snap.free))
end

local handlers = {}

--- The settings page's keys, kept account-wide in QuestHoardSettings: switching Auto round off once holds on
-- every character. They used to be per character (QuestHoardDB); `ns.MigrateSettings` moves them over.
ns.SETTING_KEYS = { "auto", "hearth", "autoArrow", "portals", "tracker", "order", "look" }

--- Moves a character's own settings into the account-wide ones. A value already account-wide wins; a character
-- that switched something off (or changed it) before the move carries that over when nothing account-wide is set.
function ns.MigrateSettings(settings, db)
    for _, key in ipairs(ns.SETTING_KEYS) do
        if settings[key] == nil then
            settings[key] = db[key]
        end
        db[key] = nil
    end
end

function handlers.ADDON_LOADED(name)
    if name ~= "QuestHoard" then
        return
    end
    QuestHoardDB = QuestHoardDB or {}
    QuestHoardDB.deferred = QuestHoardDB.deferred or {}
    QuestHoardDB.round = QuestHoardDB.round or { active = false, done = 0, skipped = {} }
    QuestHoardDB.round.skipped = QuestHoardDB.round.skipped or {}
    QuestHoardDB.minimap = QuestHoardDB.minimap or {} -- LibDBIcon's: hide, minimapPos
    QuestHoardSettings = QuestHoardSettings or {}
    ns.MigrateSettings(QuestHoardSettings, QuestHoardDB)
end

-- A round that was running at logout runs again; positions are known once you're in the world.
function handlers.PLAYER_ENTERING_WORLD()
    retries = 20
    refreshSoon()
end

-- A quest you turn in counts for the round; one you turn in or drop leaves the deferred list.
function handlers.QUEST_TURNED_IN(questID)
    if not (questID and QuestHoardDB) then
        return
    end
    if round().active and inRound[questID] then
        round().done = (round().done or 0) + 1
        inRound[questID] = nil
    end
    QuestHoardDB.deferred[questID] = nil
    refreshSoon()
end

function handlers.QUEST_REMOVED(questID)
    if questID and QuestHoardDB then
        QuestHoardDB.deferred[questID] = nil
    end
    refreshSoon()
end

handlers.QUEST_LOG_UPDATE = refreshSoon
handlers.QUEST_DATA_LOAD_RESULT = refreshSoon
handlers.BAG_UPDATE_DELAYED = refreshSoon
handlers.PLAYER_XP_UPDATE = refreshSoon
handlers.PLAYER_LEVEL_UP = refreshSoon
handlers.GET_ITEM_INFO_RECEIVED = refreshSoon
handlers.ZONE_CHANGED_NEW_AREA = refreshSoon -- a new zone: the round may be nearer from another end

local events = CreateFrame("Frame")
for event in pairs(handlers) do
    -- An event the client doesn't know throws on Forever instead of being ignored.
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, ...)
    handlers[event](...)
end)

SLASH_QUESTHOARD1 = "/hoard"
SLASH_QUESTHOARD2 = "/questhoard"
SlashCmdList.QUESTHOARD = function(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    if cmd == "" then
        ns.ToggleWindow()
    elseif cmd == "list" then
        printList()
    elseif cmd == "start" then
        ns.StartRound()
    elseif cmd == "end" or cmd == "stop" then
        ns.EndRound()
    elseif cmd == "skip" then
        local current = ns.state and ns.state.route.current
        if current then
            ns.SetSkipped(current.key, true)
        end
    elseif cmd == "arrow" then
        local current = ns.state and ns.state.route.current
        if current then
            ns.PointAt(current)
        end
    elseif cmd == "clear" then
        ns.ClearDeferred()
        say("deferrals cleared.")
    elseif cmd == "options" or cmd == "settings" then
        ns.OpenOptions()
    elseif cmd == "bags" then
        ns.ToggleBags()
    elseif cmd == "debug" then
        ns.Debug()
    else
        say("/hoard opens the window. /hoard start and /hoard end run a turn-in round, /hoard skip skips its "
            .. "stop, /hoard arrow points at it again, /hoard list prints the list, /hoard clear clears deferrals, "
            .. "/hoard bags lists the quest items you're done with, /hoard options opens the settings, "
            .. "/hoard debug prints (and saves) what the round sees.")
    end
end

--- What the round sees, for a bug report: printed in chat and kept in QuestHoardDB.debug (written at /reload).
function ns.Debug()
    local lines = {}
    local function add(fmt, ...)
        lines[#lines + 1] = fmt:format(...)
    end
    local api = QH.PolestarNav()
    local P = type(Polestar) == "table" and Polestar or nil
    local Q = P and P.QuestDB
    add("Polestar: %s, Nav.API: %s (minor %s), QuestDB loaded: %s, enabled: %s", tostring(P ~= nil),
        tostring(api and api.version), tostring(api and api.minor),
        tostring(type(Q) == "table" and Q.IsLoaded and Q.IsLoaded()),
        tostring(type(Q) == "table" and Q.IsEnabled and Q.IsEnabled()))
    add("Questie: %s, started: %s, TomTom: %s", tostring(type(Questie) == "table"),
        tostring(type(Questie) == "table" and (Questie.started or (type(Questie.API) == "table"
            and Questie.API.isReady)) or false), tostring(type(TomTom) == "table"))
    add("Sources: %s", QH.SourceStatus())
    local here = QH.Here()
    add("Here: %s", here and ("%d %.4f %.4f"):format(here.map, here.x, here.y) or "nil")
    if api and api.Active then
        local ok, active, owner = pcall(api.Active)
        local okT, target = pcall(api.Target or function() end)
        add("Polestar arrow: active %s, owner %s, target %s", tostring(ok and active), tostring(ok and owner),
            okT and type(target) == "table" and tostring(target.title) or "nil")
    end
    local a = ns.arrowState
    add("Round: active %s, done %s; arrow %s%s", tostring(round().active), tostring(round().done),
        tostring(a and a.arrow), a and a.why and (" (" .. a.why .. ")") or "")
    local hearth = QH.Hearth()
    add("Hearth: %s", hearth and ("%s (%d %.4f %.4f)"):format(hearth.name, hearth.spot.map, hearth.spot.x,
        hearth.spot.y) or "not ready, or the inn isn't known")
    local route = QH.Plan(QH.Build(QuestHoardDB.deferred), ns.PlanOptions())
    for i, s in ipairs(route.stops) do
        if i > 12 then
            add("... %d more stops", #route.stops - 12)
            break
        end
        add("%d. %s [%s via %s] %s %s %s travel %s%s%s", i, QH.StopLabel(s), s.key, tostring(s.source),
            tostring(s.map), s.x and ("%.4f"):format(s.x) or "-", s.y and ("%.4f"):format(s.y) or "-",
            s.travel and ("%ds"):format(s.travel) or "-", s.skipped and " skipped" or "",
            s.via and (" " .. QH.ViaText(s.via)) or "")
    end
    QuestHoardDB.debug = lines
    for _, line in ipairs(lines) do
        say(line)
    end
end
