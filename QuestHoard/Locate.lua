-- QuestHoard/Locate.lua
-- Where each ready quest is turned in, and the turn-in round: one stop per turn-in NPC, in the order that takes
-- the least travel from where you stand. No frames here, so tests/run_tests.lua runs it outside the game.
--
-- A spot is { map = uiMapID, x = 0..1, y = 0..1 } in the live map frame, as C_Map, TomTom and Polestar's arrow
-- take them, on a zone's map where the client has one there. Turn-in NPCs come from Polestar's quest database
-- first, then Questie's; the spawn nearest to you wins; one inside a dungeon has no spot outside. Travel time is
-- Polestar's route planner when it answers: known flight paths, boats, zeppelins and the tram, and walk-in
-- portals. Without Polestar it's the straight line at running speed. Your Hearthstone, when it's ready and the
-- inn is known, goes on the one leg it saves most on (at least two minutes); a Mage in your party standing near
-- you adds their city portals to every leg: the portal's landing, then the way on from there.

local _, ns = ...
local QH = ns.QH
local readable = QH.Readable

local RUN = 7 -- yards a second on foot
local FAR = 1e6 -- the cost of a stop no estimate reaches (another continent, no Polestar): it goes last
local CACHE_FOR = 60 -- seconds an estimate between two spots is kept
local MAGE_NEAR = 100 -- yards: a party Mage this close can open a portal for you
local PORTAL_SECONDS = 45 -- asking, the 10-second cast, stepping in and the loading screen
local HEARTH_ITEM = 6948
local HEARTH_SECONDS = 25 -- the 10-second cast and the loading screen
local HEARTH_SAVES = 120 -- seconds a leg must save before the Hearthstone goes on it
local GCD = 1.5 -- a cooldown this short is the global cooldown, not the Hearthstone's

--- A position's x and y: a Vector2D's GetXY or a plain { x, y } table. Nil when secret or not a position.
local function xy(pos)
    if type(pos) ~= "table" then
        return nil
    end
    local x, y
    if type(pos.GetXY) == "function" then
        x, y = pos:GetXY()
    else
        x, y = pos.x, pos.y
    end
    x, y = readable(x), readable(y)
    if type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    return x, y
end

--- A spot in world yards: continent, x, y. Nil when the client won't say.
function QH.World(p)
    if not (p and p.map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then
        return nil
    end
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, p.map, CreateVector2D(p.x, p.y))
    continent = ok and readable(continent)
    if type(continent) ~= "number" then
        return nil
    end
    local x, y = xy(pos)
    if not x then
        return nil
    end
    return continent, x, y
end

--- Where you stand as a spot, or nil (in an instance, or when the client won't say).
function QH.Here()
    local map = readable(C_Map.GetBestMapForUnit("player"))
    local x, y = xy(map and C_Map.GetPlayerMapPosition(map, "player"))
    if not x or (x == 0 and y == 0) then
        return nil
    end
    return { map = map, x = x, y = y }
end

--- Straight-line yards between two spots on one continent; nil otherwise.
function QH.Yards(a, b)
    local ca, ax, ay = QH.World(a)
    local cb, bx, by = QH.World(b)
    if not (ca and cb and ca == cb) then
        return nil
    end
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

function QH.MapName(map)
    local info = map and C_Map.GetMapInfo(map)
    return info and readable(info.name) or nil
end

local MAP_CONTINENT = 2 -- Enum.UIMapType: 0 cosmic, 1 world, 2 continent, 3 zone

--- A spot the arrow can take: x and y inside the map (a dungeon NPC's -1, -1 is not), moved from a continent's
-- map onto the zone's under it (the arrow and the list read better as "Badlands 52 57"). Nil when off the map.
function QH.LiveSpot(map, x, y)
    if not (map and x and y) or x < 0 or y < 0 or x > 1 or y > 1 then
        return nil
    end
    local spot = { map = map, x = x, y = y }
    local info = C_Map.GetMapInfo(map)
    local kind = info and readable(info.mapType)
    if kind and kind <= MAP_CONTINENT and C_Map.GetMapInfoAtPosition and C_Map.GetMapPosFromWorldPos then
        local ok, zone = pcall(C_Map.GetMapInfoAtPosition, map, x, y)
        local zoneMap = ok and zone and readable(zone.mapID)
        local c, wx, wy = QH.World(spot)
        if zoneMap and zoneMap ~= map and c then
            local okPos, got, pos = pcall(C_Map.GetMapPosFromWorldPos, c, CreateVector2D(wx, wy), zoneMap)
            local zx, zy = xy(okPos and got == zoneMap and pos)
            if zx and zx >= 0 and zy >= 0 and zx <= 1 and zy <= 1 then
                return { map = zoneMap, x = zx, y = zy }
            end
        end
    end
    return spot
end

---------------------------------------------------------------------------
-- Turn-in NPCs
---------------------------------------------------------------------------

--- Polestar's public Nav API (version 1 or later) when Polestar is installed and loaded.
function QH.PolestarNav()
    local api = type(Polestar) == "table" and type(Polestar.Nav) == "table" and Polestar.Nav.API
    if type(api) == "table" and (tonumber(api.version) or 0) >= 1 then
        return api
    end
    return nil
end

-- Polestar's spawns are { map, x, y (0-100), f }, f "e" marking the Era map frame. Polestar.Compat converts it:
-- MapToWorld reads the Era frame, WorldToMap gives the live frame's 0-100 back (with its own fallback when the
-- client's GetMapPosFromWorldPos names another map). Without them the Era spot is kept: most zones didn't move.
local function polestarSpot(s)
    if not (s and s.map and s.x and s.y) then
        return nil
    end
    local C = s.f == "e" and Polestar.Compat
    if C and C.MapToWorld and C.WorldToMap then
        local c, wx, wy = C.MapToWorld(s.map, s.x, s.y, s.f)
        local x, y
        if c then
            x, y = C.WorldToMap(c, wx, wy, s.map)
        end
        if x and y then
            return { map = s.map, x = x / 100, y = y / 100 }
        end
    end
    return { map = s.map, x = s.x / 100, y = s.y / 100 }
end

-- Each finder returns { { kind, id, name, spots = { spot, ... } }, ... } for a quest's turn-in, or nil.
local function polestarEnders(questID)
    local Q = QH.PolestarDB()
    local quest = Q and Q.GetQuest(questID)
    local finish = quest and quest.finish
    if not finish then
        return nil
    end
    local out = {}
    for kind, get in pairs({ npc = Q.GetNpc, object = Q.GetObject }) do
        for _, id in ipairs(finish[kind] or {}) do
            local e = get and get(id)
            if e then
                local spots = {}
                for _, s in ipairs(e.spawns or {}) do
                    spots[#spots + 1] = polestarSpot(s)
                end
                out[#out + 1] = { kind = kind, id = id, name = e.name, spots = spots }
            end
        end
    end
    return out
end

-- Questie: GetQuest(questID).Finisher = { NPC = { ids }, GameObject = { ids } }; Query*Single(id, "spawns") is
-- { [areaID] = { { x, y }, ... } } in 0-100 of the area's map, which ZoneDB:GetUiMapIdByAreaId names.
local function questieEnders(questID)
    local DB = QH.QuestieDB()
    local quest = DB and DB.GetQuest(questID)
    local finisher = quest and quest.Finisher
    local ZoneDB = finisher and QuestieLoader:ImportModule("ZoneDB")
    if not (finisher and ZoneDB and ZoneDB.GetUiMapIdByAreaId) then
        return nil
    end
    local out = {}
    for kind, list in pairs({ npc = finisher.NPC, object = finisher.GameObject }) do
        local query = kind == "npc" and DB.QueryNPCSingle or DB.QueryObjectSingle
        for _, id in ipairs(type(list) == "table" and list or {}) do
            if query then
                local spots = {}
                for areaID, coords in pairs(query(id, "spawns") or {}) do
                    local map = ZoneDB:GetUiMapIdByAreaId(areaID)
                    for _, c in ipairs(map and coords or {}) do
                        spots[#spots + 1] = { map = map, x = c[1] / 100, y = c[2] / 100 }
                    end
                end
                out[#out + 1] = { kind = kind, id = id, name = query(id, "name"), spots = spots }
            end
        end
    end
    return out
end

local FINDERS = { { name = "Polestar", find = polestarEnders }, { name = "Questie", find = questieEnders } }

--- Where a quest is turned in: { key, kind, id, name, map, x, y, source }, the spawn nearest `here` (any spawn
-- when you have no position), from the first database that has a spot for it. Nil when none has, and "indoors"
-- when a database knows the NPC but no spot of it is on an outdoor map (a dungeon's, at -1, -1).
function QH.Finisher(questID, here)
    local indoors
    for _, finder in ipairs(FINDERS) do
        local ok, enders = pcall(finder.find, questID)
        local best, bestYards
        for _, e in ipairs(ok and enders or {}) do
            for _, raw in ipairs(e.spots) do
                local s = QH.LiveSpot(raw.map, raw.x, raw.y)
                if s then
                    local yards = here and QH.Yards(here, s) or FAR
                    if not best or yards < bestYards then
                        best = { key = e.kind .. ":" .. e.id, kind = e.kind, id = e.id, name = readable(e.name),
                            map = s.map, x = s.x, y = s.y, source = finder.name }
                        bestYards = yards
                    end
                end
            end
            indoors = indoors or { key = e.kind .. ":" .. e.id, name = readable(e.name), source = finder.name }
        end
        if best then
            return best
        end
    end
    return nil, indoors
end

---------------------------------------------------------------------------
-- Travel
---------------------------------------------------------------------------

local cache = {}

local function spotKey(p)
    return p and ("%d:%d:%d"):format(p.map, math.floor(p.x * 1000), math.floor(p.y * 1000)) or "you"
end

--- Seconds from `from` (nil: where you stand) to `to`: Polestar's planner when it answers, else the straight line
-- on foot; nil when neither reaches (another continent without Polestar). Polestar is always asked from a spot,
-- never "from you", so its Hearthstone and class teleports stay out: the round places the Hearthstone itself.
function QH.TravelTime(from, to)
    local here = from or QH.Here()
    local k = spotKey(from) .. ">" .. spotKey(to) .. (from and "" or "@" .. spotKey(here))
    local now = GetTime()
    local hit = cache[k]
    if hit and now - hit.at < CACHE_FOR then
        return hit.seconds
    end
    local seconds
    local api = QH.PolestarNav()
    if api and api.Estimate then
        local ok, s = pcall(api.Estimate, here and here.map, here and here.x, here and here.y, to.map, to.x, to.y)
        if ok and type(s) == "number" then
            seconds = s
        end
    end
    if not seconds then
        local yards = here and QH.Yards(here, to)
        seconds = yards and yards / RUN
    end
    if seconds then
        cache[k] = { seconds = seconds, at = now }
    end
    return seconds
end

---------------------------------------------------------------------------
-- A party Mage's portals
---------------------------------------------------------------------------

-- The city portals (the level a Mage learns each, faction) and where each lands, in world yards (continent, x, y)
-- on its city's map. Forever kept Classic's portals (spells 10059, 11416-11420) and their levels.
QH.PORTALS = {
    { name = "Stormwind", level = 40, faction = "Alliance", map = 1453, c = 0, wx = -9003.5, wy = 870 },
    { name = "Ironforge", level = 40, faction = "Alliance", map = 1455, c = 0, wx = -4613.6, wy = -915.4 },
    { name = "Darnassus", level = 50, faction = "Alliance", map = 1457, c = 1, wx = 9664.1, wy = 2526.4 },
    { name = "Orgrimmar", level = 40, faction = "Horde", map = 1454, c = 1, wx = 1469.9, wy = -4221.5 },
    { name = "Undercity", level = 40, faction = "Horde", map = 1458, c = 0, wx = 1773.5, wy = 61.1 },
    { name = "Thunder Bluff", level = 50, faction = "Horde", map = 1456, c = 1, wx = -965, wy = 283.4 },
}

--- Where a party member stands as a spot, or nil (the game gives positions for your party only).
function QH.UnitSpot(unit)
    local map = readable(C_Map.GetBestMapForUnit(unit))
    local x, y = xy(map and C_Map.GetPlayerMapPosition(map, unit))
    if not x or (x == 0 and y == 0) then
        return nil
    end
    return { map = map, x = x, y = y }
end

local function landing(p)
    if not (C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil
    end
    local map, pos = C_Map.GetMapPosFromWorldPos(p.c, CreateVector2D(p.wx, p.wy), p.map)
    local x, y = xy(pos)
    if map ~= p.map or not x then
        return nil
    end
    return { map = map, x = x, y = y }
end

--- The portals a Mage in your party, alive, online and within MAGE_NEAR yards, can open for you now:
-- { { name = "Ironforge", mage = "Aewie", spot }, ... } (the nearest such Mage's).
function QH.PartyPortals()
    local here = QH.Here()
    if not here then
        return {}
    end
    local faction = readable(UnitFactionGroup("player"))
    local best, bestYards
    for i = 1, 4 do
        local unit = "party" .. i
        local _, class = UnitClass(unit)
        if UnitExists(unit) and readable(class) == "MAGE" and UnitIsConnected(unit) and not UnitIsDeadOrGhost(unit) then
            local spot = QH.UnitSpot(unit)
            local yards = spot and QH.Yards(here, spot)
            if yards and yards <= MAGE_NEAR and (not best or yards < bestYards) then
                best, bestYards = unit, yards
            end
        end
    end
    local out = {}
    if not best then
        return out
    end
    local level, mage = readable(UnitLevel(best)) or 0, readable(UnitName(best)) or "your Mage"
    for _, p in ipairs(QH.PORTALS) do
        local spot = p.faction == faction and level >= p.level and landing(p)
        if spot then
            out[#out + 1] = { name = p.name, mage = mage, spot = spot }
        end
    end
    return out
end

-- The quickest way from `from` (nil: you) to `stop`: seconds (FAR when nothing reaches), and the portal to ask
-- for when one is quicker ({ name, mage }).
local function legCost(from, stop, portals)
    local best = QH.TravelTime(from, stop) or FAR
    local via
    for _, p in ipairs(portals) do
        local on = QH.TravelTime(p.spot, stop)
        if on and PORTAL_SECONDS + on < best then
            best, via = PORTAL_SECONDS + on, p
        end
    end
    return best, via
end

--- Your Hearthstone when it's in your bags, off cooldown and Polestar knows the inn it's bound to:
-- { name = "Summit of Eternity", spot }; nil otherwise.
function QH.Hearth()
    local Nav = type(Polestar) == "table" and type(Polestar.Nav) == "table" and Polestar.Nav
    if not (Nav and Nav.BoundInn and C_Item.GetItemCount) then
        return nil
    end
    if (readable(C_Item.GetItemCount(HEARTH_ITEM)) or 0) < 1 then
        return nil
    end
    local cooldown = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown)
    if cooldown then
        local ok, start, duration = pcall(cooldown, HEARTH_ITEM)
        start, duration = ok and readable(start), ok and readable(duration)
        if type(start) == "number" and type(duration) == "number" and start > 0 and duration > GCD
            and start + duration > GetTime() then
            return nil
        end
    end
    local ok, inn = pcall(Nav.BoundInn)
    if not (ok and type(inn) == "table" and inn.c and inn.wx and inn.wy and C_Map.GetMapPosFromWorldPos) then
        return nil
    end
    local okPos, map, pos = pcall(C_Map.GetMapPosFromWorldPos, inn.c, CreateVector2D(inn.wx, inn.wy), inn.map)
    local x, y = xy(okPos and pos)
    local spot = x and QH.LiveSpot(readable(map), x, y)
    if not spot then
        return nil
    end
    local name = GetBindLocation and readable(GetBindLocation()) or (type(inn.names) == "table" and inn.names[1])
    return { name = name or "your inn", spot = spot }
end

-- Puts the Hearthstone on the leg of the round it saves most on, if that's at least HEARTH_SAVES. The round's
-- order stays: the stops after that leg go on from where the hearth's leg ends, as before.
local function placeHearth(stops, hearth)
    local best, bestSave, bestTravel
    for i, stop in ipairs(stops) do
        local on = QH.TravelTime(hearth.spot, stop)
        if on then
            local save = (stop.travel or FAR) - (HEARTH_SECONDS + on)
            if save >= HEARTH_SAVES and (not best or save > bestSave) then
                best, bestSave, bestTravel = i, save, HEARTH_SECONDS + on
            end
        end
    end
    if best then
        stops[best].travel = bestTravel
        stops[best].via = { hearth = true, name = hearth.name }
    end
end

---------------------------------------------------------------------------
-- The round
---------------------------------------------------------------------------

--- The turn-in round for a QH.Build snapshot: { stops, current, portals, hearth }. Quests you deferred stay out
-- of it. A stop is { key, name, map, x, y, source, quests, xp, slots, skipped, travel, via, indoors } (map nil: no
-- spot; indoors: its NPC is only inside a dungeon; via: { hearth, name } or the party Mage's { mage, name }
-- portal), one per turn-in NPC. Stops come in your order first (opts.order, stop keys, from dragging), then by
-- least travel from you and then from the stop before, then the ones you skipped, then the ones without a spot.
-- current is the first stop neither skipped nor without a spot. opts: skipped = { [stop key] = true }, order,
-- noPortals (leave a party Mage's out), noHearth.
function QH.Plan(snap, opts)
    opts = opts or {}
    local skipped = opts.skipped or {}
    local here = QH.Here()
    local byKey, open, skippedStops, unknown = {}, {}, {}, {}
    for _, q in ipairs(snap.quests) do
        if not q.deferred then
            local f, indoors = QH.Finisher(q.id, here)
            local key = (f or indoors or {}).key or ("quest:" .. q.id)
            local stop = byKey[key]
            if not stop then
                stop = { key = key, name = (f or indoors or {}).name, map = f and f.map, x = f and f.x,
                    y = f and f.y, source = (f or indoors or {}).source, indoors = not f and indoors ~= nil,
                    quests = {}, xp = 0, removals = {}, skipped = skipped[key] == true }
                byKey[key] = stop
                if not f then
                    unknown[#unknown + 1] = stop
                elseif stop.skipped then
                    skippedStops[#skippedStops + 1] = stop
                else
                    open[#open + 1] = stop
                end
            end
            stop.quests[#stop.quests + 1] = q
            stop.xp = stop.xp + q.xp
            for id, n in pairs(q.removals) do
                stop.removals[id] = (stop.removals[id] or 0) + n
            end
            q.stop = stop
        end
    end
    local portals = opts.noPortals and {} or QH.PartyPortals()
    local stops, from = {}, nil
    local function take(i)
        local stop = table.remove(open, i)
        local cost, via = legCost(from, stop, portals)
        stop.travel = cost < FAR and cost or nil
        stop.via = via
        stops[#stops + 1] = stop
        from = stop
    end
    -- Your order first, as you dragged it.
    for _, key in ipairs(opts.order or {}) do
        for i, stop in ipairs(open) do
            if stop.key == key then
                take(i)
                break
            end
        end
    end
    -- Then the quickest next, again from each stop: the greedy round a player would take.
    while #open > 0 do
        local best, bestCost
        for i, stop in ipairs(open) do
            local cost = legCost(from, stop, portals)
            if not best or cost < bestCost then
                best, bestCost = i, cost
            end
        end
        take(best)
    end
    local hearth = not opts.noHearth and QH.Hearth() or nil
    if hearth then
        placeHearth(stops, hearth)
    end
    for _, list in ipairs({ skippedStops, unknown }) do
        for _, stop in ipairs(list) do
            stops[#stops + 1] = stop
        end
    end
    for _, stop in ipairs(stops) do
        stop.slots = QH.SlotsFreed(stop.removals, snap.bags)
        stop.removals = nil
        table.sort(stop.quests, function(a, b) return a.xp > b.xp end)
    end
    local current = stops[1]
    if current and (current.skipped or not current.map) then
        current = nil
    end
    return { stops = stops, current = current, portals = portals, hearth = hearth }
end

--- A stop's label: "Salfa - Winterfall Activity", "+2 more" when it takes several quests.
function QH.StopLabel(stop)
    local first = stop.quests[1].title
    local more = #stop.quests > 1 and (" +" .. (#stop.quests - 1) .. " more") or ""
    return (stop.name and (stop.name .. " - ") or "") .. first .. more
end

--- Where a stop is: "Winterspring 27.7 34.5", or nil without a spot.
function QH.StopWhere(stop)
    if not stop.map then
        return nil
    end
    return ("%s %.1f %.1f"):format(QH.MapName(stop.map) or "?", stop.x * 100, stop.y * 100)
end

--- How a stop is reached when it's not by road: "Hearth to Summit of Eternity", "ask Aewie for Portal:
-- Ironforge"; nil otherwise.
function QH.ViaText(via)
    if not via then
        return nil
    elseif via.hearth then
        return "Hearth to " .. via.name
    end
    return "ask " .. via.mage .. " for Portal: " .. via.name
end

--- The round's travel left, in seconds: the current stop's leg (`step`, when given: from where you stand now)
-- plus every leg after it to stops that aren't skipped. Returns seconds, and how many of those stops no estimate
-- reaches (no spot, or another continent without Polestar), which the seconds leave out.
function QH.RoundTime(route, step)
    local seconds, unknown = 0, 0
    for _, stop in ipairs(route.stops) do
        if not stop.skipped then
            local leg = stop == route.current and step or stop.travel
            if stop.map and leg then
                seconds = seconds + leg
            else
                unknown = unknown + 1
            end
        end
    end
    return seconds, unknown
end
