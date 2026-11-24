-- luajit tests/run_tests.lua (from the repo root)
-- Runs QuestHoard's logic outside the game against a small fake of the WoW API.

local failures, count = 0, 0
local function test(name, fn)
    count = count + 1
    local ok, err = pcall(fn)
    if not ok then
        failures = failures + 1
        print("FAIL " .. name .. "\n  " .. tostring(err))
    end
end
local function eq(got, want, what)
    if got ~= want then
        error((what or "value") .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2)
    end
end

---------------------------------------------------------------------------
-- Fake client
---------------------------------------------------------------------------

-- world.log: quest log entries, { header = "Zone" } or { id, title, level, complete, xp, objectives, hidden,
-- noData }. world.bags[bag][slot] = { id, name, n, quest }. world.stacks[itemID] = max stack size.
-- world.maps[uiMapID] = { c = continent, ox, oy, name }: a map is 1000 yards square from world (ox, oy).
-- world.here = { map, x, y } is where you stand (nil: no position).
local world
local requested
local now = 0

local function reset()
    world = { log = {}, bags = { [0] = {} }, stacks = {}, level = 57, xp = 1000, xpMax = 10000, maxLevel = 60,
        maps = {} }
    requested = {}
    now = now + 1000 -- every test starts with no cached travel times
    Polestar, Questie, QuestieLoader, TomTom = nil, nil, nil, nil
end

local function byId(id)
    for _, q in ipairs(world.log) do
        if q.id == id then return q end
    end
end

BACKPACK_CONTAINER = 0
NUM_BAG_SLOTS = 4
NUM_TOTAL_EQUIPPED_BAG_SLOTS = 4
function issecretvalue() return false end
-- world.units.partyN = { class, level, name, map, x, y, dead, offline }: your party.
local function unitOf(unit)
    return unit == "player" and { level = world.level } or (world.units or {})[unit]
end
function UnitLevel(unit) return unitOf(unit or "player").level end
function UnitExists(unit) return unitOf(unit) ~= nil end
function UnitClass(unit)
    local u = unitOf(unit)
    return u and u.class, u and u.class
end
function UnitName(unit) return unitOf(unit).name end
function UnitIsConnected(unit) return not unitOf(unit).offline end
function UnitIsDeadOrGhost(unit) return unitOf(unit).dead or false end
function UnitFactionGroup() return "Alliance" end
function UnitXP() return world.xp end
function UnitXPMax() return world.xpMax end
function GetMaxPlayerLevel() return world.maxLevel end
function GetQuestLogRewardXP(id)
    local q = byId(id)
    return (q and not q.noData) and q.xp or 0
end
function HaveQuestRewardData(id) return not byId(id).noData end
C_QuestLog = {
    GetNumQuestLogEntries = function() return #world.log end,
    GetInfo = function(i)
        local q = world.log[i]
        if q.header then
            return { title = q.header, isHeader = true }
        end
        return { questID = q.id, title = q.title, level = q.level, isHeader = false, isHidden = q.hidden or false,
            isTask = false }
    end,
    IsComplete = function(id) return byId(id).complete or false end,
    ReadyForTurnIn = function() return false end,
    GetQuestObjectives = function(id) return byId(id).objectives or {} end,
    RequestLoadQuestByID = function(id) requested[#requested + 1] = id end,
    -- world.done = { [questID] = true }: handed in; world.repeatable likewise.
    IsOnQuest = function(id) return byId(id) ~= nil end,
    IsQuestFlaggedCompleted = function(id) return (world.done or {})[id] == true end,
    IsRepeatableQuest = function(id) return (world.repeatable or {})[id] == true end,
}
C_Container = {
    GetContainerNumSlots = function(bag) return world.bags[bag] and 16 or 0 end,
    GetContainerNumFreeSlots = function(bag)
        if not world.bags[bag] then return 0, 0 end
        local used = 0
        for _ in pairs(world.bags[bag]) do used = used + 1 end
        return 16 - used, 0
    end,
    GetContainerItemInfo = function(bag, slot)
        local it = world.bags[bag] and world.bags[bag][slot]
        return it and { itemID = it.id, itemName = it.name, stackCount = it.n, quality = it.quality or 1,
            hasNoValue = it.noValue or false } or nil
    end,
    GetContainerItemQuestInfo = function(bag, slot)
        local it = world.bags[bag] and world.bags[bag][slot]
        return { isQuestItem = it and it.quest ~= nil, questID = it and it.quest, isActive = false }
    end,
}
-- world.items[itemID] = { class, price, spell }: what C_Item knows of an item.
local function itemData(id)
    return (world.items or {})[id] or {}
end
C_Item = {
    GetItemMaxStackSizeByID = function(id) return world.stacks[id] end,
    GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, itemData(id).class end,
    GetItemInfo = function(id)
        return "name", nil, nil, nil, nil, nil, nil, nil, nil, nil, itemData(id).price
    end,
    GetItemSpell = function(id) return itemData(id).spell end,
}
function GetTime() return now end
function CreateVector2D(x, y) return { x = x, y = y } end
local userWaypoint
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { map = map, x = x, y = y } end }
C_Map = {
    GetWorldPosFromMapPos = function(map, pos)
        local m = world.maps[map]
        if not m then return nil end
        return m.c, { x = m.ox + pos.x * 1000, y = m.oy + pos.y * 1000 }
    end,
    GetMapPosFromWorldPos = function(c, pos, map)
        local m = world.maps[map]
        if not (m and m.c == c) then return nil end
        return map, { x = (pos.x - m.ox) / 1000, y = (pos.y - m.oy) / 1000 }
    end,
    GetBestMapForUnit = function(unit)
        local u = unit == "player" and world.here or (world.units or {})[unit]
        return u and u.map
    end,
    GetPlayerMapPosition = function(_, unit)
        local u = unit == "player" and world.here or (world.units or {})[unit]
        return u and { x = u.x, y = u.y }
    end,
    GetMapInfo = function(map) return world.maps[map] and { name = world.maps[map].name } end,
    SetUserWaypoint = function(point) userWaypoint = point end,
    CanSetUserWaypointOnMap = function() return true end,
}
C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }

-- Put stacks in the backpack: bag({ id, name, n, quest }, ...).
local function bag(...)
    for i, it in ipairs({ ... }) do
        world.bags[0][i] = it
    end
end
local function item(have, need, name)
    return { text = have .. "/" .. need .. " " .. name, type = "item", finished = have >= need,
        numFulfilled = have, numRequired = need }
end

local ns = {}
for _, file in ipairs({ "Logic.lua", "Locate.lua", "Arrow.lua", "Cleanup.lua" }) do
    assert(loadfile("QuestHoard/" .. file))("QuestHoard", ns)
end
local QH = ns.QH

---------------------------------------------------------------------------
-- Tests
---------------------------------------------------------------------------

test("item names from Forever's and older clients' objective lines", function()
    eq(QH.ItemName("6/6 Troll Tusk"), "Troll Tusk")
    eq(QH.ItemName("Troll Tusk: 6/6"), "Troll Tusk")
    eq(QH.ItemName("0/1 "), nil, "counts alone")
end)

test("only quests ready to turn in, biggest XP first, with their log zone and share of the level", function()
    reset()
    world.log = {
        { header = "Felwood" },
        { id = 1, title = "Small", complete = true, xp = 500 },
        { id = 2, title = "Unfinished", complete = false, xp = 9000 },
        { header = "Winterspring" },
        { id = 3, title = "Big", complete = true, xp = 2500 },
        { id = 4, title = "Hidden", complete = true, xp = 9000, hidden = true },
    }
    local snap = QH.Build({})
    eq(#snap.quests, 2, "ready quests")
    eq(snap.quests[1].title, "Big")
    eq(snap.quests[1].zone, "Winterspring")
    eq(snap.quests[1].pct, 25, "2500 of a 10000 level")
    eq(snap.quests[2].zone, "Felwood")
    eq(snap.now.xp, 3000)
    eq(snap.now.pct, 30)
end)

test("deferred quests stay listed but leave the Ready totals", function()
    reset()
    world.log = {
        { id = 1, title = "A", complete = true, xp = 4000 },
        { id = 2, title = "B", complete = true, xp = 1000 },
    }
    local snap = QH.Build({ [1] = true })
    eq(#snap.quests, 2)
    eq(snap.quests[1].deferred, true)
    eq(snap.now.count, 1)
    eq(snap.now.xp, 1000)
    eq(snap.deferred.xp, 4000)
    eq(snap.all.xp, 5000)
end)

test("turning in past a level shows where it lands", function()
    reset()
    world.xp = 8000
    world.log = { { id = 1, title = "A", complete = true, xp = 4000 } }
    local snap = QH.Build({})
    eq(QH.After(snap, snap.now.xp), 120, "8000 + 4000 of a 10000 level")
end)

test("a quest without reward data asks the server and counts as unknown", function()
    reset()
    world.log = { { id = 7, title = "Slow", complete = true, xp = 900, noData = true } }
    local snap = QH.Build({})
    eq(snap.quests[1].xpKnown, false)
    eq(snap.all.unknown, 1)
    eq(requested[1], 7, "asked for quest 7")
end)

test("at the level cap quests pay nothing", function()
    reset()
    world.level = 60
    world.log = { { id = 1, title = "A", complete = true, xp = 4000 } }
    local snap = QH.Build({})
    eq(snap.atMax, true)
    eq(snap.quests[1].xp, 0)
end)

test("objective items free their slots; leftovers past the requirement keep theirs", function()
    reset()
    world.stacks = { [100] = 20, [200] = 20 }
    world.log = {
        { id = 1, title = "Tusks", complete = true, xp = 10, objectives = { item(6, 6, "Troll Tusk") } },
        { id = 2, title = "Pelts", complete = true, xp = 5, objectives = { item(10, 10, "Pelt") } },
    }
    -- Tusks: exactly 6 in one stack. Pelts: 25 in two stacks, 10 taken, 15 left fit one stack.
    bag({ id = 100, name = "Troll Tusk", n = 6 }, { id = 200, name = "Pelt", n = 20 },
        { id = 200, name = "Pelt", n = 5 })
    local snap = QH.Build({})
    eq(snap.quests[1].slots, 1, "tusks")
    eq(snap.quests[2].slots, 1, "pelts: 2 stacks to 1")
    eq(snap.all.slots, 2)
    eq(snap.free, 13, "16 slots, 3 used")
end)

test("two quests wanting the same item free its slots only together", function()
    reset()
    world.stacks = { [300] = 20 }
    world.log = {
        { id = 1, title = "A", complete = true, xp = 10, objectives = { item(5, 5, "Ore") } },
        { id = 2, title = "B", complete = true, xp = 5, objectives = { item(5, 5, "Ore") } },
    }
    bag({ id = 300, name = "Ore", n = 10 })
    local snap = QH.Build({})
    eq(snap.quests[1].slots, 0, "A alone leaves 5")
    eq(snap.quests[2].slots, 0, "B alone leaves 5")
    eq(snap.all.slots, 1, "both take all 10")
    snap = QH.Build({ [2] = true })
    eq(snap.now.slots, 0, "B deferred: the ore stays")
end)

test("items the game ties to the quest go entirely", function()
    reset()
    world.log = { { id = 9, title = "Letter", complete = true, xp = 10 } }
    bag({ id = 400, name = "Sealed Letter", n = 1, quest = 9 }, { id = 401, name = "Other Letter", n = 1, quest = 8 })
    local snap = QH.Build({})
    eq(snap.quests[1].slots, 1)
end)

test("objective items come from Polestar, then Questie, then the name", function()
    reset()
    world.stacks = { [500] = 20, [501] = 20, [502] = 20 }
    world.log = { { id = 1, title = "A", complete = true, xp = 10, objectives = { item(3, 3, "Shard") } } }
    -- Three items named "Shard", each freeing a different number of slots when 3 go: Polestar's 500 (one stack
    -- of 3: 1 slot), Questie's 502 (stacks of 1 and 2: 2 slots), and 501, which the name match picks as the last
    -- one scanned (30 in a stack: 0 slots).
    bag({ id = 500, name = "Shard", n = 3 }, { id = 502, name = "Shard", n = 1 }, { id = 502, name = "Shard", n = 2 },
        { id = 501, name = "Shard", n = 30 })
    local polestarQuest = { objectives = { { kind = "item", id = 500 } } }
    local polestarLoaded = true
    local questieQuest = { ObjectiveData = { { Type = "item", Id = 502 } } }
    local questieDB = { GetQuest = function() return questieQuest end }
    local function slots() return QH.Build({}).quests[1].slots end

    eq(slots(), 0, "no database: by name")
    Polestar = { QuestDB = { IsLoaded = function() return polestarLoaded end,
        GetQuest = function() return polestarQuest end } }
    Questie = { started = true }
    QuestieLoader = { ImportModule = function(_, name) return name == "QuestieDB" and questieDB or nil end }
    eq(slots(), 1, "Polestar first")
    polestarLoaded = false
    eq(slots(), 2, "Questie while Polestar's database isn't loaded")
    polestarLoaded = true
    polestarQuest.objectives[1].id = 999
    eq(slots(), 2, "Questie when Polestar names an item you don't hold")
    questieQuest.ObjectiveData[1].Id = 998
    eq(slots(), 0, "neither held: by name")
    Questie.started = false
    eq(QH.SourceStatus(), "Polestar: on, Questie: not loaded")
end)

---------------------------------------------------------------------------
-- The round
---------------------------------------------------------------------------

-- Polestar with a quest database of turn-ins: quests[questID] = npc id (nil: no turn-in known), npcs[id] =
-- { name, spawns }. opts.nav and opts.compat stand in for Polestar.Nav.API and Polestar.Compat.
local function polestar(quests, npcs, opts)
    opts = opts or {}
    Polestar = {
        QuestDB = {
            IsLoaded = function() return true end,
            GetQuest = function(id)
                return { objectives = {}, finish = { npc = quests[id] and { quests[id] } or {} } }
            end,
            GetNpc = function(id) return npcs[id] end,
            GetObject = function() return nil end,
        },
        Nav = opts.nav and { API = opts.nav } or nil,
        Compat = opts.compat,
    }
end

local function winterspring()
    world.maps[1] = { c = 1, ox = 0, oy = 0, name = "Winterspring" }
    world.here = { map = 1, x = 0.1, y = 0.1 }
end

test("one stop per turn-in NPC, nearest first, its quests biggest XP first", function()
    reset()
    winterspring()
    world.log = {
        { id = 1, title = "Near small", complete = true, xp = 100 },
        { id = 2, title = "Far", complete = true, xp = 200 },
        { id = 3, title = "Near big", complete = true, xp = 300 },
    }
    polestar({ [1] = 10, [2] = 20, [3] = 10 }, {
        [10] = { name = "Salfa", spawns = { { map = 1, x = 12, y = 12 } } },
        [20] = { name = "Donova", spawns = { { map = 1, x = 80, y = 80 } } },
    })
    local route = QH.Plan(QH.Build({}))
    eq(#route.stops, 2)
    eq(route.current, route.stops[1])
    eq(route.stops[1].name, "Salfa")
    eq(route.stops[1].xp, 400)
    eq(QH.StopLabel(route.stops[1]), "Salfa - Near big +1 more")
    eq(QH.StopWhere(route.stops[1]), "Winterspring 12.0 12.0")
    eq(route.stops[2].name, "Donova")
end)

test("Polestar's travel time orders the round over the straight line", function()
    reset()
    winterspring()
    world.log = {
        { id = 1, title = "Near", complete = true, xp = 100 },
        { id = 2, title = "Far but a flight away", complete = true, xp = 100 },
    }
    polestar({ [1] = 10, [2] = 20 }, {
        [10] = { name = "Near", spawns = { { map = 1, x = 12, y = 12 } } },
        [20] = { name = "Flight", spawns = { { map = 1, x = 80, y = 80 } } },
    }, { nav = { version = 1, Estimate = function(_, _, _, _, toX) return toX > 0.5 and 5 or 50 end } })
    eq(QH.Plan(QH.Build({})).stops[1].name, "Flight")
end)

test("skipped stops come after the open ones, then quests nobody can place; deferred ones stay out", function()
    reset()
    winterspring()
    world.log = {
        { id = 1, title = "Skipped", complete = true, xp = 100 },
        { id = 2, title = "Open", complete = true, xp = 100 },
        { id = 4, title = "Nowhere", complete = true, xp = 100 },
        { id = 5, title = "Held", complete = true, xp = 100 },
    }
    polestar({ [1] = 10, [2] = 20, [5] = 10 }, {
        [10] = { name = "A", spawns = { { map = 1, x = 12, y = 12 } } },
        [20] = { name = "B", spawns = { { map = 1, x = 80, y = 80 } } },
    })
    local route = QH.Plan(QH.Build({ [5] = true }), { skipped = { ["npc:10"] = true } })
    eq(#route.stops, 3)
    eq(route.stops[1].name, "B")
    eq(route.current, route.stops[1])
    eq(route.stops[2].skipped, true)
    eq(#route.stops[2].quests, 1, "the deferred quest isn't on the stop")
    eq(route.stops[3].map, nil, "no spot")
    route = QH.Plan(QH.Build({ [5] = true }), { skipped = { ["npc:10"] = true, ["npc:20"] = true } })
    eq(route.current, nil, "nothing left to point at")
end)

-- You stand in Winterspring (map 1); A is near you, H far off on map 3, where your Hearthstone's inn is.
local function hearthWorld(cooldown)
    winterspring()
    world.maps[3] = { c = 2, ox = 0, oy = 0, name = "Hyjal" }
    world.log = {
        { id = 1, title = "Near", complete = true, xp = 100 },
        { id = 2, title = "Hyjal", complete = true, xp = 100 },
    }
    local asked = {}
    local nav = { version = 1, Estimate = function(fromMap, fromX, _, toMap)
        asked[#asked + 1] = fromMap
        if fromMap == nil then
            return 1 -- Polestar's own "from you", Hearthstone included: QuestHoard mustn't ask it this way
        elseif fromMap == 3 then
            return toMap == 3 and 30 or 1200
        end
        return toMap == 3 and 1200 or (fromX < 0.11 and 30 or 20)
    end }
    polestar({ [1] = 10, [2] = 20 }, {
        [10] = { name = "A", spawns = { { map = 1, x = 12, y = 12 } } },
        [20] = { name = "H", spawns = { { map = 3, x = 50, y = 50 } } },
    }, { nav = nav })
    Polestar.Nav.BoundInn = function() return { c = 2, wx = 400, wy = 400, map = 3 } end
    C_Item.GetItemCount = function(id) return id == 6948 and 1 or 0 end
    C_Container.GetItemCooldown = function() return cooldown and (now - 10) or 0, cooldown and 1800 or 0 end
    GetBindLocation = function() return "Summit of Eternity" end
    return asked
end

test("the Hearthstone goes on the long leg, not first: the near stop comes first", function()
    reset()
    local asked = hearthWorld(false)
    local route = QH.Plan(QH.Build({}))
    eq(route.stops[1].name, "A", "near first, though Polestar's own hearth would make Hyjal quickest")
    eq(route.stops[1].via, nil)
    eq(route.stops[2].name, "H")
    eq(QH.ViaText(route.stops[2].via), "Hearth to Summit of Eternity")
    eq(route.stops[2].travel, 25 + 30)
    for _, from in ipairs(asked) do
        eq(from ~= nil, true, "every estimate starts from a spot")
    end

    reset()
    hearthWorld(true) -- on cooldown
    route = QH.Plan(QH.Build({}))
    eq(route.stops[2].via, nil)
    eq(route.stops[2].travel, 1200)
    eq(QH.Plan(QH.Build({}), { noHearth = true }).stops[2].via, nil)
end)

test("the round's time: every leg not skipped, the current one from where you stand", function()
    local a = { map = 1, travel = 30 }
    local route = { current = a, stops = { a, { map = 1, travel = 1200 }, { map = 1, travel = 999, skipped = true },
        { map = 3 }, { quests = {} } } }
    eq(select(1, QH.RoundTime(route)), 1230)
    eq(select(2, QH.RoundTime(route)), 2, "another continent and no spot aren't timed")
    eq(QH.RoundTime(route, 90), 1290, "the current leg from where you stand now")
end)

test("your dragged order comes first; the rest follow quickest", function()
    reset()
    winterspring()
    world.log = {
        { id = 1, title = "Near", complete = true, xp = 100 },
        { id = 2, title = "Mid", complete = true, xp = 100 },
        { id = 3, title = "Far", complete = true, xp = 100 },
    }
    polestar({ [1] = 10, [2] = 20, [3] = 30 }, {
        [10] = { name = "A", spawns = { { map = 1, x = 12, y = 12 } } },
        [20] = { name = "B", spawns = { { map = 1, x = 40, y = 40 } } },
        [30] = { name = "C", spawns = { { map = 1, x = 80, y = 80 } } },
    })
    local route = QH.Plan(QH.Build({}), { order = { "npc:30", "npc:gone" } })
    eq(route.stops[1].name, "C")
    eq(route.stops[2].name, "B", "then quickest from C")
    eq(route.stops[3].name, "A")
    eq(route.current.name, "C")
end)

test("a turn-in NPC inside a dungeon has no spot: it says so and goes last", function()
    reset()
    winterspring()
    world.log = { { id = 1, title = "Kharan", complete = true, xp = 100 }, { id = 2, title = "Out", complete = true,
        xp = 50 } }
    polestar({ [1] = 10, [2] = 20 }, {
        [10] = { name = "Kharan Mighthammer", spawns = { { map = 1, x = -1, y = -1 } } },
        [20] = { name = "Outside", spawns = { { map = 1, x = 50, y = 50 } } },
    })
    local route = QH.Plan(QH.Build({}))
    eq(route.stops[1].name, "Outside")
    eq(route.stops[2].name, "Kharan Mighthammer")
    eq(route.stops[2].map, nil)
    eq(route.stops[2].indoors, true)
end)

test("Questie places the turn-in when Polestar's database doesn't", function()
    reset()
    winterspring()
    world.log = { { id = 1, title = "Belle's Ring", complete = true, xp = 100 } }
    polestar({}, {})
    local DB = {
        GetQuest = function() return { Finisher = { NPC = { 30 } } } end,
        QueryNPCSingle = function(_, field)
            return field == "name" and "Michelle Belle" or { [1519] = { { 50, 25 } } }
        end,
    }
    local ZoneDB = { GetUiMapIdByAreaId = function(_, area) return area == 1519 and 1 or nil end }
    Questie = { started = true }
    QuestieLoader = { ImportModule = function(_, name) return name == "QuestieDB" and DB or ZoneDB end }
    local stop = QH.Plan(QH.Build({})).current
    eq(stop.source, "Questie")
    eq(stop.name, "Michelle Belle")
    eq(stop.x, 0.5)
    eq(stop.y, 0.25)
end)

test("Polestar's Era-frame spawns land in the live map frame", function()
    reset()
    winterspring()
    world.log = { { id = 1, title = "Q", complete = true, xp = 100 } }
    -- The Era frame sits 5 yards off the live one here; the live map is 1000 yards across.
    local compat = {
        MapToWorld = function(_, x, y) return 1, x * 10 + 5, y * 10 + 5 end,
        WorldToMap = function(c, wx, wy, map) return c == 1 and map == 1 and wx / 10, wy / 10 end,
    }
    polestar({ [1] = 10 }, { [10] = { name = "N", spawns = { { map = 1, x = 40, y = 60, f = "e" } } } },
        { compat = compat })
    local stop = QH.Plan(QH.Build({})).current
    eq(stop.x, 0.405)
    eq(stop.y, 0.605)

    compat.WorldToMap = function() return nil end -- Polestar can't place it live: the Era spot stands
    stop = QH.Plan(QH.Build({})).current
    eq(stop.x, 0.4)
    eq(stop.y, 0.6)
end)

test("the arrow is Polestar's, else TomTom's, else the game's waypoint", function()
    reset()
    local stop = { key = "npc:1", name = "Salfa", map = 1, x = 0.5, y = 0.5, quests = { { title = "Q" } } }
    local navigated, cancelled = {}, {}
    local takes = true
    polestar({}, {}, { nav = { version = 1,
        Navigate = function(owner, map, x, y, title)
            navigated[#navigated + 1] = owner .. " " .. map .. " " .. x .. " " .. y .. " " .. title
            return takes
        end,
        Cancel = function(owner) cancelled[#cancelled + 1] = owner end,
    } })
    local added, removed = {}, {}
    TomTom = {
        AddWaypoint = function(_, map, x, y, opts)
            added[#added + 1] = opts.title
            return "uid" .. #added
        end,
        RemoveWaypoint = function(_, uid) removed[#removed + 1] = uid end,
    }
    eq(QH.PointArrow(stop), "Polestar")
    eq(navigated[1], "QuestHoard 1 0.5 0.5 Salfa - Q")
    eq(#added, 0, "TomTom untouched")
    takes = false
    eq(QH.PointArrow(stop), "TomTom")
    eq(QH.PointArrow(stop), "TomTom")
    eq(removed[1], "uid1", "the old TomTom waypoint goes")
    QH.ClearArrow()
    eq(cancelled[1], "QuestHoard")
    eq(removed[2], "uid2")
    Polestar, TomTom = nil, nil
    userWaypoint = nil
    eq(QH.PointArrow(stop), "the game's waypoint")
    eq(userWaypoint.map, 1)
    eq(QH.PointArrow({ quests = { { title = "Q" } } }), nil, "no spot, no arrow")
end)

test("a party Mage standing near you puts a portal on the round when it's quicker", function()
    reset()
    winterspring()
    world.maps[1455] = { c = 0, ox = -5000, oy = -1500, name = "Ironforge" } -- the portal lands at about 38.6 58.5
    world.log = {
        { id = 1, title = "In Ironforge", complete = true, xp = 100 },
        { id = 2, title = "In Winterspring", complete = true, xp = 100 },
    }
    polestar({ [1] = 10, [2] = 20 }, {
        [10] = { name = "Pebblebitty", spawns = { { map = 1455, x = 40, y = 60 } } },
        [20] = { name = "Salfa", spawns = { { map = 1, x = 50, y = 50 } } },
    })
    local mage = { class = "MAGE", level = 57, name = "Aewie", map = 1, x = 0.12, y = 0.1 }
    world.units = { party1 = { class = "WARRIOR", level = 57, name = "Tank", map = 1, x = 0.1, y = 0.1 },
        party2 = mage }
    local route = QH.Plan(QH.Build({}))
    eq(route.stops[1].name, "Pebblebitty", "another continent, a portal away")
    eq(route.stops[1].via.name, "Ironforge")
    eq(route.stops[1].via.mage, "Aewie")
    eq(route.stops[2].via, nil)

    mage.x = 0.7 -- 600 yards off: not near enough to ask
    route = QH.Plan(QH.Build({}))
    eq(route.stops[1].name, "Salfa")
    eq(route.stops[2].travel, nil, "no way to Ironforge without the portal")

    mage.x, mage.level = 0.12, 35 -- near, but too low for portals
    eq(#QH.PartyPortals(), 0)
    mage.level, mage.dead = 57, true
    eq(#QH.PartyPortals(), 0, "a dead Mage opens nothing")
end)

test("bag cleanup: done quest items to sell, delete or bank; items still wanted stay off the list", function()
    reset()
    world.log = { { id = 6, title = "On it", complete = false, xp = 1 } }
    world.done = { [1] = true, [2] = true, [3] = true, [7] = true, [9] = true }
    world.repeatable = { [9] = true }
    local Q = 12 -- the quest item class
    world.items = {
        [100] = { class = Q, price = 25 }, [101] = { class = Q, price = 0 }, [102] = { class = Q, price = 10 },
        [103] = { class = Q }, [104] = { class = Q, price = 5 }, [105] = { class = Q }, [106] = { class = Q },
        [107] = { class = 7, price = 10 }, [108] = { class = Q, price = 3 }, [109] = { class = Q, price = 4 },
    }
    world.bags[0] = {
        { id = 100, name = "Tusk", n = 3 }, { id = 100, name = "Tusk", n = 1 }, -- two stacks: two slots
        { id = 101, name = "Note", n = 1 }, { id = 102, name = "Locket", n = 1, quality = 2 },
        { id = 103, name = "Key", n = 1 }, { id = 104, name = "Horde Seal", n = 1 },
        { id = 105, name = "Log Item", n = 1 }, { id = 106, name = "Guide Item", n = 1 },
        { id = 107, name = "Linen Cloth", n = 20 }, { id = 108, name = "Mystery", n = 1 },
        { id = 109, name = "Token", n = 1 },
    }
    local uses = { [100] = { 1 }, [101] = { 2 }, [102] = { 3 }, [103] = { 4 }, [104] = { 5 }, [105] = { 6 },
        [106] = { 1 }, [107] = { 7 }, [109] = { 9 } }
    eq(select(2, QH.Cleanup(QH.ScanBags())), "needs Polestar's quest database (Polestar: not installed)")
    polestar({}, {})
    local QDB = Polestar.QuestDB
    QDB.ItemQuests = function(id) return uses[id] end
    QDB.IsItemNeeded = function(id) return id == 106 end -- the running guide wants it later
    QDB.QuestRecord = function(q) return { q = q } end
    QDB.PlayerContext = function() return { faction = 1 } end
    QDB.IsEligible = function(rec) return rec.q ~= 5 end -- quest 5 is the other faction's
    QDB.GetQuestTitle = function(q) return "Quest " .. q end

    local got = {}
    for _, e in ipairs(QH.Cleanup(QH.ScanBags())) do
        got[#got + 1] = e.name .. ":" .. e.action
    end
    eq(table.concat(got, " "), "Tusk:sell Horde Seal:sell Note:delete Key:bank Locket:bank Token:bank",
        "most slots first, then by name; banks last")
    local list = QH.Cleanup(QH.ScanBags())
    eq(list[1].stacks, 2)
    eq(list[1].price, 25)
    eq(list[4].reason, "for Quest 4 (not done yet)")
    eq(list[5].reason, "keepsake (green or better); its quests are done")
    eq(list[6].reason, "for Quest 9 (repeatable)")
    eq(QH.CleanupSlots(list), 7)
end)

print(("%d tests, %d failed"):format(count, failures))
if failures > 0 then
    os.exit(1)
end
