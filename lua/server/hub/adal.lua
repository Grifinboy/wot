--[[
  Хроники Азерота — начало пути в Шаттрате.
  SQL: sql/world/07_shattrath_start.sql, sql/world/08_empty_black_morass.sql.

  Проводница фракции (Орда — эльфийка крови Селария, Альянс — дренейка Келиара) отправляет к наару А'далу.
  Вокруг А'дала кольцо закрытых порталов — страницы истории, которые ещё не открыты.
  Взяв «Начало начал», игрок видит, как А'дал открывает первый портал. Портал переносит в эхо
  Тёмного портала (Чёрные топи), там квест засчитывается и появляется портал обратно в Шаттрат.

  NPC ставятся в игре: .npc add 9100011 (А'дал), 9100020 (Селария), 9100021 (Келиара).
]]
Chronicles = Chronicles or {}

local G = {
    DEITY = 9100011,
    PERSONAS = { [9100011] = "adal", [9100020] = "guide_horde", [9100021] = "guide_alliance" }, -- «живые» NPC (ключ API)
    PORTAL = 9100030, DORMANT = 9100031, BACK = 9100032,
    QUESTS = { [9100100] = true, [9100103] = true }, -- «Начало начал»: Альянс, Орда
    RING_RADIUS = 14,     -- кольцо порталов вокруг А'дала
    RING_COUNT  = 7,      -- всего мест; первое (перед А'далом) — портал первой главы
    PORTAL_TIME = 300,    -- секунд держится открытый портал
    ECHO = { map = 269, x = -1496.24, y = 7034.7, z = 32.5619, o = 1.75699 }, -- вход в Чёрные топи
    BACK_DIST = 5,        -- портал назад — за спиной у прибывшего
    HUB_FALLBACK = { map = 530, x = -1863.216, y = 5428.882, z = -9.705, o = 2.125 },
    LINES = {
        open = "Смотри.",
        go   = "Иди. Там ты всё поймёшь.",
    },
}

local QUEST_STATUS_COMPLETE, QUEST_STATUS_INCOMPLETE, QUEST_STATUS_REWARDED = 1, 3, 6
local EMOTE_CAST = 463
local EV_MAP_CHANGE = 28
local GOSSIP_HELLO = 1
local CREATURE_ON_ADD, CREATURE_ON_QUEST_ACCEPT = 36, 31
local GO_ON_USE = 14

local function Say(c, text)
    local S = Chronicles.Scenes
    if S and S.SayBubble then S.SayBubble(c, text) else c:SendUnitSay(text, 0) end
end

local function Hub() return (Chronicles.HubPoint and Chronicles.HubPoint()) or G.HUB_FALLBACK end

local function Ground(obj, x, y, z)
    local h = obj:GetMap():GetHeight(x, y)
    if h and math.abs(h - z) < 15 then return h end
    return z
end

-- Место i кольца (1 — прямо перед А'далом); портал смотрит на А'дала
local function Slot(c, i)
    local a = c:GetO() + (i - 1) * 2 * math.pi / G.RING_COUNT
    local x, y = c:GetX() + math.cos(a) * G.RING_RADIUS, c:GetY() + math.sin(a) * G.RING_RADIUS
    return x, y, Ground(c, x, y, c:GetZ()), a + math.pi
end

local function QuestState(player)
    for q in pairs(G.QUESTS) do
        local s = player:GetQuestStatus(q)
        if s ~= 0 then return q, s end
    end
end

-- Проводницы и А'дал «живые»; вокруг А'дала — кольцо закрытых порталов (живёт, пока он в мире)
local function OnAdd(_, c)
    local persona = G.PERSONAS[c:GetEntry()]
    if persona and Chronicles.Ai then Chronicles.Ai.Enable(c, persona) end
    if c:GetEntry() ~= G.DEITY then return end
    c:RegisterEvent(function(_, _, _, cr)
        if not cr then return end
        for i = 2, G.RING_COUNT do
            local x, y, z, o = Slot(cr, i)
            cr:SummonGameObject(G.DORMANT, x, y, z, o, 0)
        end
    end, 1000, 1)
end

-- Открыть портал первой главы (если ещё не открыт)
local function OpenPortal(c)
    for _, go in ipairs(c:GetGameObjectsInRange(G.RING_RADIUS + 5, G.PORTAL) or {}) do
        if go:IsSpawned() then return end
    end
    Say(c, G.LINES.open)
    c:PerformEmote(EMOTE_CAST)
    c:RegisterEvent(function(_, _, _, cr)
        if not cr then return end
        local x, y, z, o = Slot(cr, 1)
        cr:SummonGameObject(G.PORTAL, x, y, z, o, G.PORTAL_TIME)
        Say(cr, G.LINES.go)
    end, 1500, 1)
end

local function OnAccept(_, player, c, quest)
    if G.QUESTS[quest:GetId()] then OpenPortal(c) end
end

-- Квест взят, а портал уже закрылся (вышел из игры, долго ходил) — А'дал откроет снова при разговоре
local function OnHello(_, player, c)
    local _, s = QuestState(player)
    if s == QUEST_STATUS_INCOMPLETE then OpenPortal(c) end
    return false -- обычное меню с квестами
end

-- Порталы
local function OnUse(_, go, player)
    local entry = go:GetEntry()
    if entry == G.PORTAL then
        local _, s = QuestState(player)
        if s == QUEST_STATUS_INCOMPLETE or s == QUEST_STATUS_COMPLETE or s == QUEST_STATUS_REWARDED then
            -- Глава своей фракции (chapters/), иначе — вход в Чёрные топи
            local Ch = Chronicles.Chapters
            if not (Ch and Ch.Enter(player)) then
                local e = G.ECHO
                player:Teleport(e.map, e.x, e.y, e.z, e.o)
            end
        end
    elseif entry == G.BACK then
        local h = Hub()
        player:Teleport(h.map, h.x, h.y, h.z, h.o)
    end
    return true
end

-- Прибытие в эхо: засчитать квест. Если главы для фракции нет — сразу портал назад
-- (исчезнет, когда игрок уйдёт с карты); если глава есть, портал появится после её задания.
local function OnMapChange(_, player)
    if player:GetMapId() ~= G.ECHO.map then return end
    player:RegisterEvent(function(_, _, _, p)
        if not p or p:GetMapId() ~= G.ECHO.map then return end
        local q, s = QuestState(p)
        if q and s == QUEST_STATUS_INCOMPLETE then p:CompleteQuest(q) end
        local Ch = Chronicles.Chapters
        local def = Ch and Ch.DefFor(p, G.ECHO.map)
        if def and Ch.StartPos(def) then return end
        local e, d = G.ECHO, G.BACK_DIST
        local x, y = e.x - math.cos(e.o) * d, e.y - math.sin(e.o) * d
        p:SummonGameObject(G.BACK, x, y, Ground(p, x, y, e.z), e.o, 0)
    end, 2500, 1)
end

for entry in pairs(G.PERSONAS) do RegisterCreatureEvent(entry, CREATURE_ON_ADD, OnAdd) end
RegisterCreatureEvent(G.DEITY, CREATURE_ON_QUEST_ACCEPT, OnAccept)
RegisterCreatureGossipEvent(G.DEITY, GOSSIP_HELLO, OnHello)
RegisterGameObjectEvent(G.PORTAL, GO_ON_USE, OnUse)
RegisterGameObjectEvent(G.BACK, GO_ON_USE, OnUse)
RegisterPlayerEvent(EV_MAP_CHANGE, OnMapChange)

Chronicles.Gate = G
print("[Chronicles] adal.lua loaded")
