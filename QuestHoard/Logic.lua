-- QuestHoard/Logic.lua
-- What the window shows: the quests in your log that are ready to turn in, the XP each pays as a share of your
-- level, the bag slots turning it in frees, and which ones you've put off (deferred). No frames here, so
-- tests/run_tests.lua runs it outside the game.
--
-- Bag slots: turning a quest in takes the items its "item" objectives asked for (numRequired of each) and any item
-- the game ties to that quest in your bags (C_Container.GetContainerItemQuestInfo's questID). A slot is freed when
-- the stacks left over fit in fewer slots than now. Objective items come from Polestar's quest database first,
-- then Questie's, and else from the name in the objective's text.

local _, ns = ...

local QH = {}
ns.QH = QH

local HUGE = math.huge

local function readable(v)
    if issecretvalue and issecretvalue(v) then
        return nil
    end
    return v
end

QH.Readable = readable

--- The item name in an item objective's text: Forever writes "2/6 Troll Tusk", older clients "Troll Tusk: 2/6".
function QH.ItemName(text)
    text = readable(text)
    if type(text) ~= "string" then
        return nil
    end
    local name = text:gsub("^%s*%d+%s*/%s*%d+%s+", ""):gsub("%s*:%s*%d+%s*/%s*%d+%s*$", "")
    name = name:match("^%s*(.-)%s*$")
    return name ~= "" and name or nil
end

---------------------------------------------------------------------------
-- Bags
---------------------------------------------------------------------------

local function lastBag()
    return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
end

--- What's in your bags: items[itemID] = { count, stacks, maxStack, name, quality, noValue, questItem, link },
-- byName[name] = itemID, forQuest[questID] = { [itemID] = true } (items the game ties to a quest) and free, the
-- empty slots in bags any item fits in.
function QH.ScanBags()
    local bags = { items = {}, byName = {}, forQuest = {}, free = 0 }
    for bag = BACKPACK_CONTAINER or 0, lastBag() do
        local free, family = C_Container.GetContainerNumFreeSlots(bag)
        if free and (family == nil or family == 0) then
            bags.free = bags.free + free
        end
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and readable(info.itemID)
            if id then
                local item = bags.items[id]
                if not item then
                    item = { count = 0, stacks = 0, biggest = 0 }
                    bags.items[id] = item
                end
                local n = readable(info.stackCount) or 1
                item.count = item.count + n
                item.stacks = item.stacks + 1
                item.biggest = math.max(item.biggest, n)
                local name = readable(info.itemName)
                if name then
                    bags.byName[name] = id
                    item.name = name
                end
                item.quality = readable(info.quality)
                item.noValue = readable(info.hasNoValue)
                item.link = readable(info.hyperlink)
                local quest = C_Container.GetContainerItemQuestInfo
                    and C_Container.GetContainerItemQuestInfo(bag, slot)
                local qid = quest and readable(quest.questID)
                if qid then
                    bags.forQuest[qid] = bags.forQuest[qid] or {}
                    bags.forQuest[qid][id] = true
                end
                item.questItem = item.questItem or (quest and readable(quest.isQuestItem)) or qid ~= nil
                item.questActive = item.questActive or (quest and readable(quest.isActive)) or false
            end
        end
    end
    for id, item in pairs(bags.items) do
        local max = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
        -- Before the game has the item's data, the biggest stack you hold is the best guess.
        item.maxStack = math.max(readable(max) or 0, item.biggest, 1)
    end
    return bags
end

---------------------------------------------------------------------------
-- Quest databases (optional): which item an objective is about
---------------------------------------------------------------------------

-- Polestar.QuestDB (the load-on-demand Polestar_QuestDB) while it's loaded: GetQuest(questID).objectives[index]
-- is { kind = "item"|"kill"|..., id }, the index matching the quest log's for nearly every quest.
local function polestarDB()
    local Q = type(Polestar) == "table" and Polestar.QuestDB
    if type(Q) == "table" and Q.IsLoaded and Q.GetQuest and Q.IsLoaded() then
        return Q
    end
    return nil
end

-- Questie's QuestieDB module (QuestieLoader:ImportModule("QuestieDB"), data from the QuestieDB addon) once
-- Questie has started. QuestieDB.GetQuest(questID).ObjectiveData is keyed by the same index as
-- C_QuestLog.GetQuestObjectives, each entry { Type = "item"|"monster"|..., Id }.
local function questieDB()
    if type(Questie) ~= "table" or type(QuestieLoader) ~= "table" or not QuestieLoader.ImportModule then
        return nil
    end
    if not (Questie.started or (type(Questie.API) == "table" and Questie.API.isReady)) then
        return nil
    end
    local DB = QuestieLoader:ImportModule("QuestieDB")
    return type(DB) == "table" and DB.GetQuest and DB or nil
end

--- The quest databases, asked in this order: { name, ready = function() -> db or nil,
-- item = function(db, questID, index) -> itemID or nil, installed = function() -> bool }.
QH.Sources = {
    {
        name = "Polestar",
        installed = function() return type(Polestar) == "table" end,
        ready = polestarDB,
        item = function(Q, questID, index)
            local quest = Q.GetQuest(questID)
            local o = quest and quest.objectives and quest.objectives[index]
            return o and o.kind == "item" and o.id or nil
        end,
    },
    {
        name = "Questie",
        installed = function() return type(Questie) == "table" end,
        ready = questieDB,
        item = function(DB, questID, index)
            local quest = DB.GetQuest(questID)
            local o = quest and quest.ObjectiveData and quest.ObjectiveData[index]
            return type(o) == "table" and o.Type == "item" and o.Id or nil
        end,
    },
}

-- The item a quest database names for an objective, if you hold it: the first database that knows one wins, and
-- one you don't hold (an index that doesn't match the log) passes to the next.
local function sourceItem(questID, index, bags)
    for _, source in ipairs(QH.Sources) do
        local db = source.ready()
        local ok, id = db ~= nil, nil
        if ok then
            ok, id = pcall(source.item, db, questID, index)
        end
        if ok and id and bags.items[id] then
            return id
        end
    end
    return nil
end

--- Each database's state for the status line: "Polestar: on, Questie: not installed".
function QH.SourceStatus()
    local out = {}
    for _, source in ipairs(QH.Sources) do
        local state = not source.installed() and "not installed" or source.ready() and "on" or "not loaded"
        out[#out + 1] = source.name .. ": " .. state
    end
    return table.concat(out, ", ")
end

--- Whether a quest database is installed but not ready yet (loading after login, or switched off).
function QH.SourcesLoading()
    for _, source in ipairs(QH.Sources) do
        if source.installed() and not source.ready() then
            return true
        end
    end
    return false
end

QH.PolestarDB = polestarDB
QH.QuestieDB = questieDB

---------------------------------------------------------------------------
-- Quests
---------------------------------------------------------------------------

--- Whether the player is at the level cap (quests pay no XP there).
function QH.AtMaxLevel()
    local max = GetMaxPlayerLevel and GetMaxPlayerLevel()
    return max ~= nil and UnitLevel("player") >= max
end

--- The XP a quest in your log pays: xp, known. known is false while the game hasn't sent the quest's reward
-- data; QH.QuestXP asks for it, and QUEST_DATA_LOAD_RESULT says when it's in.
function QH.QuestXP(questID)
    if QH.AtMaxLevel() then
        return 0, true
    end
    local xp = readable(GetQuestLogRewardXP(questID)) or 0
    if xp > 0 then
        return xp, true
    end
    if HaveQuestRewardData and not HaveQuestRewardData(questID) then
        if C_QuestLog.RequestLoadQuestByID then
            C_QuestLog.RequestLoadQuestByID(questID)
        end
        return 0, false
    end
    return xp, true
end

--- The items turning a quest in takes: { [itemID] = count }, math.huge for "all of it".
function QH.Removals(questID, bags)
    local out = {}
    for index, o in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
        if readable(o.type) == "item" then
            local id = sourceItem(questID, index, bags) or bags.byName[QH.ItemName(o.text) or ""]
            local need = readable(o.numRequired) or 0
            if id and need > 0 then
                out[id] = (out[id] or 0) + need
            end
        end
    end
    for id in pairs(bags.forQuest[questID] or {}) do
        out[id] = HUGE
    end
    return out
end

local function merge(into, removals)
    for id, n in pairs(removals) do
        into[id] = (into[id] or 0) + n
    end
    return into
end

--- The bag slots freed once these items are gone: { [itemID] = count } against a QH.ScanBags result.
function QH.SlotsFreed(removals, bags)
    local freed = 0
    for id, n in pairs(removals) do
        local item = bags.items[id]
        if item then
            local left = math.max(item.count - n, 0)
            local after = math.min(item.stacks, math.ceil(left / item.maxStack))
            freed = freed + item.stacks - after
        end
    end
    return freed
end

--- The quests in your log that are ready to turn in: { id, title, level, zone } in log order.
function QH.ReadyQuests()
    local out, zone = {}, nil
    local n = C_QuestLog.GetNumQuestLogEntries() or 0
    for i = 1, n do
        local info = C_QuestLog.GetInfo(i)
        if info then
            if info.isHeader then
                zone = readable(info.title)
            elseif not info.isHidden and not info.isTask and info.questID
                and (C_QuestLog.IsComplete(info.questID) or C_QuestLog.ReadyForTurnIn(info.questID)) then
                out[#out + 1] = {
                    id = info.questID, title = readable(info.title) or ("Quest " .. info.questID),
                    level = readable(info.level), zone = zone,
                }
            end
        end
    end
    return out
end

local function total()
    return { count = 0, xp = 0, pct = 0, slots = 0, removals = {}, unknown = 0 }
end

local function add(t, q)
    t.count = t.count + 1
    t.xp = t.xp + q.xp
    if not q.xpKnown then
        t.unknown = t.unknown + 1
    end
    merge(t.removals, q.removals)
end

--- Everything the window shows. deferred is { [questID] = true }. Returns { level, xp, xpMax, atMax, free,
-- quests (XP highest first, each with xp, xpKnown, pct, slots, deferred), now (the ones not deferred),
-- deferred, all }, each total { count, xp, pct, slots, unknown } with pct the share of your current level and
-- slots counted together (two quests wanting the same item free its slots once).
function QH.Build(deferred)
    deferred = deferred or {}
    local bags = QH.ScanBags()
    local xpMax = readable(UnitXPMax("player")) or 0
    local snap = {
        level = UnitLevel("player"), xp = readable(UnitXP("player")) or 0, xpMax = xpMax,
        atMax = QH.AtMaxLevel(), free = bags.free, bags = bags, quests = {},
        now = total(), deferred = total(), all = total(),
    }
    local function pct(xp)
        return xpMax > 0 and xp * 100 / xpMax or 0
    end
    for _, q in ipairs(QH.ReadyQuests()) do
        q.xp, q.xpKnown = QH.QuestXP(q.id)
        q.pct = pct(q.xp)
        q.removals = QH.Removals(q.id, bags)
        q.slots = QH.SlotsFreed(q.removals, bags)
        q.deferred = deferred[q.id] == true
        snap.quests[#snap.quests + 1] = q
        add(q.deferred and snap.deferred or snap.now, q)
        add(snap.all, q)
    end
    table.sort(snap.quests, function(a, b)
        if a.xp ~= b.xp then
            return a.xp > b.xp
        end
        return a.title < b.title
    end)
    for _, t in ipairs({ snap.now, snap.deferred, snap.all }) do
        t.pct = pct(t.xp)
        t.slots = QH.SlotsFreed(t.removals, bags)
        t.removals = nil
    end
    return snap
end

--- Where turning in xp would leave you, as a share of the current level: 143 means a level and 43% of the next
-- (the next level's size is taken as this one's; it's a little bigger in game).
function QH.After(snap, xp)
    if snap.xpMax <= 0 then
        return 0
    end
    return (snap.xp + xp) * 100 / snap.xpMax
end
