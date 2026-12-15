--[[
  Хроники Азерота — Хранитель Хроник и первый квест «Начало начал».
  SQL: sql/world/07_keeper_quest.sql (существо 9100010, квест 9100100, вход в Чёрные топи с 1-го уровня),
       sql/world/08_empty_black_morass.sql (пустой инстанс под главу 1).

  Хранитель стоит в Шаттрате (ставится в игре: .npc add 9100010) и выдаёт квест.
  Пока квест взят, в его меню есть «Открой мне путь в эхо»: перенос в Чёрные топи (карта 269).
  По прибытии квест засчитывается, рядом появляется Хранитель — ему квест и сдаётся, он же возвращает в Шаттрат.
]]
Chronicles = Chronicles or {}

local K = {
    ENTRY = 9100010,
    QUEST = 9100100,
    TEXT_HUB = 9100010, TEXT_ECHO = 9100011, -- npc_text: шапка меню в Шаттрате и в эхе
    ECHO = { map = 269, x = -1496.24, y = 7034.7, z = 32.5619, o = 1.75699 }, -- вход в Чёрные топи
    ECHO_KEEPER_DIST = 6,  -- Хранитель в эхе встаёт перед игроком на этом расстоянии
    AI = true,             -- Хранитель «живой» (ChatGPT), если задан ключ API
    HUB_FALLBACK = { map = 530, x = -1863.216, y = 5428.882, z = -9.705, o = 2.125 },
    LINES = {
        accept  = "Тогда в путь. Когда будешь готов, скажи мне, и я открою дорогу.",
        send    = "Закрой глаза. Слушай болото.",
        arrive  = "Чёрные топи. Отсюда всё началось.",
        back    = "Возвращайся в Шаттрат. Эхо дождётся тебя.",
        reward  = "Первая страница перевёрнута.",
    },
}

local QUEST_STATUS_COMPLETE, QUEST_STATUS_INCOMPLETE = 1, 3
local GOSSIP_ICON_CHAT, GOSSIP_ICON_TAXI = 0, 2
local OPT_ECHO, OPT_BACK = 1, 2
local EV_MAP_CHANGE = 28
local GOSSIP_HELLO, GOSSIP_SELECT = 1, 2
local CREATURE_ON_ADD, CREATURE_ON_QUEST_ACCEPT, CREATURE_ON_QUEST_REWARD = 36, 31, 34
local SUMMON_MANUAL = 8

local function Say(c, text)
    local S = Chronicles.Scenes
    if S and S.SayBubble then S.SayBubble(c, text) else c:SendUnitSay(text, 0) end
end

local function Hub()
    return (Chronicles.HubPoint and Chronicles.HubPoint()) or K.HUB_FALLBACK
end

local function InEcho(obj) return obj:GetMapId() == K.ECHO.map end

-- Меню
local function OnHello(_, player, c)
    player:GossipClearMenu()
    player:GossipAddQuests(c)
    if InEcho(c) then
        player:GossipMenuAddItem(GOSSIP_ICON_TAXI, "Верни меня в Шаттрат.", 0, OPT_BACK)
        player:GossipSendMenu(K.TEXT_ECHO, c)
    else
        if player:GetQuestStatus(K.QUEST) == QUEST_STATUS_INCOMPLETE then
            player:GossipMenuAddItem(GOSSIP_ICON_TAXI, "Открой мне путь в эхо Тёмного портала.", 0, OPT_ECHO)
        end
        player:GossipSendMenu(K.TEXT_HUB, c)
    end
    return true
end

local pendingEcho = {} -- [guidLow] = true: летит в эхо, по прибытии — засчитать квест и поставить Хранителя

local function OnSelect(_, player, c, _, intid)
    player:GossipComplete()
    if intid == OPT_ECHO then
        Say(c, K.LINES.send)
        c:PerformEmote(1)
        pendingEcho[player:GetGUIDLow()] = true
        player:RegisterEvent(function(_, _, _, p)
            if p then local e = K.ECHO; p:Teleport(e.map, e.x, e.y, e.z, e.o) end
        end, 2000, 1)
    elseif intid == OPT_BACK then
        Say(c, K.LINES.back)
        player:RegisterEvent(function(_, _, _, p)
            if p then local h = Hub(); p:Teleport(h.map, h.x, h.y, h.z, h.o) end
        end, 1500, 1)
    end
    return true
end

-- Хранитель в эхе: один на инстанс, перед входом
local function EchoKeeper(player)
    for _, cr in ipairs(player:GetCreaturesInRange(40, K.ENTRY) or {}) do return cr end
    local e, d = K.ECHO, K.ECHO_KEEPER_DIST
    local x, y = e.x + math.cos(e.o) * d, e.y + math.sin(e.o) * d
    local z = player:GetMap():GetHeight(x, y) or e.z
    return player:SpawnCreature(K.ENTRY, x, y, z, e.o + math.pi, SUMMON_MANUAL)
end

local function OnMapChange(_, player)
    if not InEcho(player) then return end
    local low = player:GetGUIDLow()
    local flown = pendingEcho[low]
    pendingEcho[low] = nil
    player:RegisterEvent(function(_, _, _, p)
        if not p or not InEcho(p) then return end
        local keeper = EchoKeeper(p)
        if p:GetQuestStatus(K.QUEST) == QUEST_STATUS_INCOMPLETE then p:CompleteQuest(K.QUEST) end
        if keeper and flown then Say(keeper, K.LINES.arrive) end
    end, 2500, 1)
end

local function OnAdd(_, c)
    if K.AI and Chronicles.Ai then Chronicles.Ai.Enable(c, "questgiver") end
end

local function OnAccept(_, player, c, quest)
    if quest:GetId() == K.QUEST then Say(c, K.LINES.accept) end
end

local function OnReward(_, player, c, quest)
    if quest:GetId() == K.QUEST then Say(c, K.LINES.reward) end
end

RegisterCreatureGossipEvent(K.ENTRY, GOSSIP_HELLO, OnHello)
RegisterCreatureGossipEvent(K.ENTRY, GOSSIP_SELECT, OnSelect)
RegisterCreatureEvent(K.ENTRY, CREATURE_ON_ADD, OnAdd)
RegisterCreatureEvent(K.ENTRY, CREATURE_ON_QUEST_ACCEPT, OnAccept)
RegisterCreatureEvent(K.ENTRY, CREATURE_ON_QUEST_REWARD, OnReward)
RegisterPlayerEvent(EV_MAP_CHANGE, OnMapChange)

Chronicles.Keeper = K
print("[Chronicles] keeper.lua loaded")
