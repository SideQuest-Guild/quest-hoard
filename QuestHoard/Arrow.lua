-- QuestHoard/Arrow.lua
-- Points an arrow at a stop: Polestar's arrow first (Polestar.Nav.API, its public API), then TomTom's (the arrow
-- Questie drives), then the game's own waypoint. No frames here.

local _, ns = ...
local QH = ns.QH

local OWNER = "QuestHoard"
local tomtomWaypoint -- the TomTom waypoint QuestHoard set, to take it off again

local function title(stop)
    return QH.StopLabel(stop)
end

-- Each returns true (it took the spot), false (it turned it down) or nil (not installed).
local function viaPolestar(stop)
    local api = QH.PolestarNav()
    if not (api and api.Navigate) then
        return nil
    end
    local ok, done = pcall(api.Navigate, OWNER, stop.map, stop.x, stop.y, title(stop))
    return ok and done == true
end

local function viaTomTom(stop)
    if not (type(TomTom) == "table" and TomTom.AddWaypoint) then
        return nil
    end
    if tomtomWaypoint and TomTom.RemoveWaypoint then
        pcall(TomTom.RemoveWaypoint, TomTom, tomtomWaypoint)
    end
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, stop.map, stop.x, stop.y,
        { title = title(stop), crazy = true, from = OWNER, persistent = false })
    tomtomWaypoint = ok and uid or nil
    return tomtomWaypoint ~= nil
end

local function viaGame(stop)
    if not (UiMapPoint and C_Map.SetUserWaypoint) then
        return nil
    end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(stop.map) then
        return false
    end
    local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(stop.map, stop.x, stop.y))
    if ok and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    return ok
end

local ARROWS = {
    { name = "Polestar", point = viaPolestar },
    { name = "TomTom", point = viaTomTom },
    { name = "the game's waypoint", point = viaGame },
}

--- Points the first arrow that takes it at `stop`; returns that arrow's name, or nil and why: "no spot" (no
-- database knows where it is), or the arrows that turned it down ("Polestar, TomTom refused").
function QH.PointArrow(stop)
    if not (stop and stop.map) then
        return nil, "no spot"
    end
    local refused = {}
    for _, arrow in ipairs(ARROWS) do
        local took = arrow.point(stop)
        if took then
            if arrow.name ~= "TomTom" and tomtomWaypoint and type(TomTom) == "table" and TomTom.RemoveWaypoint then
                pcall(TomTom.RemoveWaypoint, TomTom, tomtomWaypoint) -- a fallback's waypoint from before
                tomtomWaypoint = nil
            end
            return arrow.name
        elseif took == false then
            refused[#refused + 1] = arrow.name
        end
    end
    return nil, table.concat(refused, ", ") .. " refused"
end

--- Takes QuestHoard's target off Polestar's arrow and TomTom (the game's waypoint stays: it may be yours).
function QH.ClearArrow()
    local api = QH.PolestarNav()
    if api and api.Cancel then
        pcall(api.Cancel, OWNER)
    end
    if tomtomWaypoint and type(TomTom) == "table" and TomTom.RemoveWaypoint then
        pcall(TomTom.RemoveWaypoint, TomTom, tomtomWaypoint)
    end
    tomtomWaypoint = nil
end

--- Which arrow a stop would go to now: "Polestar", "TomTom" or "the game's waypoint".
function QH.ArrowName()
    if QH.PolestarNav() and QH.PolestarNav().Navigate then
        return "Polestar"
    elseif type(TomTom) == "table" and TomTom.AddWaypoint then
        return "TomTom"
    end
    return "the game's waypoint"
end
