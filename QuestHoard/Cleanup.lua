-- QuestHoard/Cleanup.lua
-- Quest items in your bags that no quest you can still do needs: what to sell, delete or put in the bank. Pure
-- logic over a QH.ScanBags result and Polestar's quest database (Polestar.QuestDB, its runtime API); no frames.
--
-- Only quest items count (the game's quest item class, or an item it ties to a quest, or one that starts a
-- quest): a stack of Linen Cloth some quest also wants is your business. For each:
--   keep (not listed): a quest in your log asks for it, or Polestar's running guide wants it later.
--   bank: a quest you haven't done and can still take uses or starts it, or a repeatable one does; or it's a
--     keepsake (it has a use, it's green or better, or it's cosmetic) from quests you've all handed in.
--   sell: every quest it's for is handed in, and a vendor pays for it.
--   delete: the same, and a vendor gives nothing.
-- Items no database knows any quest for aren't listed: "no known use" is not "no use".

local _, ns = ...
local QH = ns.QH

local QUEST_CLASS = 12 -- Enum.ItemClass.Questitem

local function readable(v)
    return QH.Readable(v)
end

local function call(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a = pcall(fn, ...)
    return ok and a or nil
end

local function itemClass(id)
    if not (C_Item and C_Item.GetItemInfoInstant) then
        return nil
    end
    local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(id)
    return readable(classID)
end

local function sellPrice(id, item)
    if item.noValue then
        return 0
    end
    if not (C_Item and C_Item.GetItemInfo) then
        return nil
    end
    local price = select(11, C_Item.GetItemInfo(id))
    return readable(price)
end

local function keepsake(id, item)
    if (item.quality or 1) >= 2 then
        return "green or better"
    end
    if C_Item and C_Item.GetItemSpell and readable(C_Item.GetItemSpell(id)) then
        return "has a use"
    end
    if C_Item and C_Item.IsCosmeticItem and readable(C_Item.IsCosmeticItem(id)) then
        return "cosmetic"
    end
    return nil
end

-- Whether you could still take quest q: Polestar's faction, race and class check when it answers; yes otherwise.
local function canTake(Q, q, ctx)
    local rec = call(Q.QuestRecord, q)
    if not (rec and ctx and Q.IsEligible) then
        return true
    end
    local ok, eligible = pcall(Q.IsEligible, rec, ctx)
    return not ok or eligible ~= false
end

local function title(Q, q)
    return call(Q.GetQuestTitle, q) or ("quest " .. q)
end

--- The quests Polestar knows an item for (starts, asks for or uses it), or nil.
local function questsFor(Q, id)
    local list = {}
    local seen = {}
    for _, get in ipairs({ Q.ItemQuests, Q.StartedBy }) do
        for _, q in ipairs(call(get, id) or {}) do
            if not seen[q] then
                seen[q] = true
                list[#list + 1] = q
            end
        end
    end
    return #list > 0 and list or nil
end

local function stillWanted(id, item)
    if item.questActive then
        return true
    end
    local Q = QH.PolestarDB()
    if call(Q.IsItemNeeded, id) then
        return true
    end
    local QoL = Polestar.QoL
    return QoL and call(QoL.Kept, id) ~= nil or false
end

--- { { id, name, link, count, stacks, action = "bank"|"sell"|"delete", reason, price (each, copper) }, ... },
-- sells and deletes first (most slots first), then banks; or nil and why ("needs Polestar's quest database").
function QH.Cleanup(bags)
    local Q = QH.PolestarDB()
    if not Q then
        return nil, "needs Polestar's quest database (Polestar: " .. (type(Polestar) == "table" and "not loaded"
            or "not installed") .. ")"
    end
    local log = C_QuestLog
    local ctx = Q.PlayerContext and call(Q.PlayerContext)
    local out = {}
    for id, item in pairs(bags.items) do
        local quests = questsFor(Q, id)
        local questy = item.questItem or itemClass(id) == QUEST_CLASS or call(Q.StartedBy, id) ~= nil
        if quests and questy and not stillWanted(id, item) then
            local action, reason
            for _, q in ipairs(quests) do
                if log.IsOnQuest and log.IsOnQuest(q) then
                    action = "keep"
                    break
                end
                local done = log.IsQuestFlaggedCompleted and log.IsQuestFlaggedCompleted(q)
                if not done and canTake(Q, q, ctx) then
                    action, reason = "bank", "for " .. title(Q, q) .. " (not done yet)"
                elseif done and log.IsRepeatableQuest and log.IsRepeatableQuest(q) and not action then
                    action, reason = "bank", "for " .. title(Q, q) .. " (repeatable)"
                end
            end
            if not action then
                local why = keepsake(id, item)
                local price = sellPrice(id, item)
                if why then
                    action, reason = "bank", "keepsake (" .. why .. "); its quests are done"
                elseif price and price > 0 then
                    action, reason = "sell", "its quests are done"
                elseif price == 0 then
                    action, reason = "delete", "its quests are done; no vendor value"
                else
                    action, reason = "sell", "its quests are done (price loading)"
                end
            end
            if action ~= "keep" then
                out[#out + 1] = { id = id, name = item.name, link = item.link, count = item.count,
                    stacks = item.stacks, action = action, reason = reason, price = sellPrice(id, item) }
            end
        end
    end
    local rank = { sell = 1, delete = 1, bank = 2 }
    table.sort(out, function(a, b)
        if rank[a.action] ~= rank[b.action] then
            return rank[a.action] < rank[b.action]
        elseif a.stacks ~= b.stacks then
            return a.stacks > b.stacks
        end
        return (a.name or "") < (b.name or "")
    end)
    return out
end

--- Bag slots the list frees: every stack of the items to sell, delete or bank.
function QH.CleanupSlots(list)
    local n = 0
    for _, e in ipairs(list or {}) do
        n = n + e.stacks
    end
    return n
end
