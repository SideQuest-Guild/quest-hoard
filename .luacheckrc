std = "lua51"
max_line_length = 120
unused_args = false -- WoW handler signatures are fixed

globals = {
    "QuestHoardDB", "QuestHoardSettings", "SLASH_QUESTHOARD1", "SLASH_QUESTHOARD2", "QuestHoard_OnAddonCompartmentClick",
}

-- The WoW client API the addon reads.
local client = {
    "BACKPACK_CONTAINER", "C_Container", "C_Item", "C_QuestLog", "C_Timer", "CLOSE", "CreateFrame",
    "GameTooltip", "GetMaxPlayerLevel", "GetQuestLogRewardXP", "HaveQuestRewardData", "NUM_BAG_SLOTS",
    "NUM_TOTAL_EQUIPPED_BAG_SLOTS", "UIParent", "UnitLevel", "UnitXP", "UnitXPMax", "issecretvalue", "wipe",
    "Polestar", "Questie", "QuestieLoader", "TomTom", "EllesmereUI", -- optional databases, arrows and look
    "C_Map", "C_SuperTrack", "CreateVector2D", "GetTime", "UiMapPoint",
    "UnitClass", "UnitExists", "UnitFactionGroup", "UnitIsConnected", "UnitIsDeadOrGhost", "UnitName",
    "Settings", "SettingsPanel", "CreateSettingsButtonInitializer", "LibStub", "IsShiftKeyDown",
    "C_CurrencyInfo", "GetCoinTextureString", "GetBindLocation",
}

read_globals = {
    -- Blizzard-owned: set our own key only; assigning the table itself taints every Blizzard read of it.
    SlashCmdList = { fields = { QUESTHOARD = { read_only = false } } },
    UISpecialFrames = { read_only = false, other_fields = true },
}
for _, name in ipairs(client) do
    table.insert(read_globals, name)
end

-- The WoW client has no `os` or `io`.
files["QuestHoard/"] = { not_globals = { "os", "io" } }
-- Third-party libraries, kept exactly as their authors ship them.
exclude_files = { "QuestHoard/Libs/" }
-- The tests define the fake client.
files["tests/"] = { globals = client }
