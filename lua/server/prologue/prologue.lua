--[[
  Хроники Азерота — Пролог «Душа без мира»
  Сценарий: docs/scenario-act1.md, раздел «Пролог».

  Новый персонаж при первом входе переносится на Лунную поляну, к святилищу Ремула,
  в отдельную фазу. Он — огонёк с баффом «Призрак» в центре круга призыва:
    Орда    — таурены-шаманы и Старейшина Тахо Голос Предков,
    Альянс  — ночные эльфы-друиды и Архидруид Лаэлин Зов Луны.
  Старейшина приветствует душу, круг завершает ритуал, душа возрождается в Шаттрате.

  Нужно:
    sql/world/02_prologue.sql                  (acore_world)
    sql/characters/00_chronicles_schema.sql    (acore_characters)

  GM-команда для теста: .prologue  — запустить пролог текущим персонажем заново.
]]

local C = {
    -- Лунная поляна, святилище Ремула (game_tele ShrineOfRemulos)
    PLACE = { map = 1, x = 7841.73, y = -2209.34, z = 471.118, o = 5.23693 },
    -- Шаттрат, Терраса Света
    HUB   = { map = 530, x = -1838.16, y = 5301.79, z = -12.428, o = 1.7673 },

    PHASE        = 1024,  -- личная фаза пролога: обычный мир (фаза 1) не виден и не видит
    PHASE_NORMAL = 1,

    CIRCLE = {
        horde    = { member = 9100005, elder = 9100006 }, -- шаманы круга, Старейшина Тахо Голос Предков
        alliance = { member = 9100007, elder = 9100008 }, -- друиды круга, Архидруид Лаэлин Зов Луны
    },
    CIRCLE_COUNT  = 6,    -- заклинателей в круге (плюс старейшина перед персонажем)
    CIRCLE_RADIUS = 6,

    EMOTE_CHANNEL = 468,  -- EMOTE_STATE_SPELL_CHANNEL_OMNI: каст с поднятыми руками
    EMOTE_CAST    = 463,  -- EMOTE_ONESHOT_SPELL_CAST_OMNI: короткий каст (финал ритуала)

    GHOST_AURA    = 9036, -- бафф «Призрак»
    ROOT_AURA     = 42716,-- обездвиживание без визуала (Self Root Forever)
    WISP_DISPLAY  = 10045,-- персонаж — огонёк до перерождения
    REBIRTH_SPELL = 635,  -- Свет небес (ранг 1): вспышка при перерождении
    NPC_ADAL      = 18481,

    SCENE_DELAY   = 4000, -- пауза после переноса: клиент должен выйти из экрана загрузки
}

local EV_LOGIN, EV_LOGOUT = 3, 4
local EV_MAP_CHANGE, EV_FIRST_LOGIN, EV_COMMAND = 28, 30, 42
local LANG_UNIVERSAL = 0
local TEAM_HORDE = 1
local SUMMON_MANUAL = 8

local pending = {}   -- [guidLow] = true: пролог начнётся по прибытии на место
local rebirth = {}   -- [guidLow] = true: персонаж летит в Шаттрат после пролога
local runs    = {}   -- [guidLow] = { spawns = {guid...}, elderGuid }

------------------------------------------------------------------------
-- Тексты
------------------------------------------------------------------------
local ELDER = {
    horde = {
        greet  = "Добро пожаловать, душа! Мы рады тебе! И надеемся, ты нам поможешь!",
        world  = "Этот мир зовётся Азерот. Его память истекает кровью, и предки привели тебя, чтобы ты её запомнил.",
        ritual = "Духи предков! Примите эту душу и дайте ей путь!",
        bye    = "Иди к свету, душа. Он проведёт тебя дальше. Мы ещё встретимся.",
    },
    alliance = {
        greet  = "Добро пожаловать, душа! Мы рады тебе! И надеемся, ты нам поможешь!",
        world  = "Этот мир зовётся Азерот. Его память истекает кровью, и Элуна привела тебя, чтобы ты её запомнил.",
        ritual = "Элуна, озари эту душу и дай ей путь!",
        bye    = "Иди к свету, душа. Он проведёт тебя дальше. Мы ещё встретимся.",
    },
}

local function Faction(player)
    return (player:GetTeam() == TEAM_HORDE) and "horde" or "alliance"
end

local function Sys(player, text, style)
    if Chronicles and Chronicles.System then
        Chronicles.System(player, text, style)
    else
        player:SendBroadcastMessage("|cff33ccff[Система]|r " .. text)
    end
end

local function Screen(player, text)
    player:SendAreaTriggerMessage(text)
end

------------------------------------------------------------------------
-- База персонажей
------------------------------------------------------------------------
local function DbEnsureRow(guidLow)
    CharDBExecute("INSERT IGNORE INTO chronicle_character (guid) VALUES (" .. guidLow .. ")")
end

local function DbPrologueState(guidLow)
    -- nil = записи нет (персонаж создан до установки пролога), 0 = не пройден, 1 = пройден
    local q = CharDBQuery("SELECT prologue_done FROM chronicle_character WHERE guid = " .. guidLow)
    if not q then return nil end
    return q:GetUInt8(0)
end

local function DbSetPrologueDone(guidLow, done)
    CharDBExecute("UPDATE chronicle_character SET prologue_done = " .. (done and 1 or 0) ..
        ", knowledge = GREATEST(knowledge, " .. (done and "0.5" or "0") .. ") WHERE guid = " .. guidLow)
end

------------------------------------------------------------------------
-- Вспомогательное
------------------------------------------------------------------------
local function After(player, ms, fn)
    -- Таймер на персонаже. В колбэке используем только переданный объект:
    -- ссылки на объекты между событиями в ALE недействительны.
    player:RegisterEvent(function(_, _, _, p) if p and p:IsInWorld() then fn(p) end end, ms, 1)
end

local function GetUnit(player, guid)
    if not guid then return nil end
    return player:GetMap():GetWorldObject(guid)
end

local function Run(player)
    return runs[player:GetGUIDLow()]
end

local function Cleanup(player)
    local run = Run(player)
    if not run then return end
    for _, guid in ipairs(run.spawns) do
        local c = GetUnit(player, guid)
        if c then c:DespawnOrUnsummon(0) end
    end
    runs[player:GetGUIDLow()] = nil
end

local function Spawn(player, run, entry, x, y, z, o)
    local c = player:SpawnCreature(entry, x, y, z, o, SUMMON_MANUAL)
    if not c then
        print("[Chronicles] prologue: не удалось создать существо " .. entry ..
              " (применён ли sql/world/02_prologue.sql и перезапущен ли worldserver?)")
        return nil
    end
    c:SetPhaseMask(C.PHASE, true)
    table.insert(run.spawns, c:GetGUID())
    return c
end

local function EachSpawn(player, fn)
    local run = Run(player)
    if not run then return end
    for _, guid in ipairs(run.spawns) do
        local c = GetUnit(player, guid)
        if c then fn(c) end
    end
end

local function Elder(player)
    local run = Run(player)
    return run and GetUnit(player, run.elderGuid)
end

local function ElderSay(player, key)
    if not Run(player) then return end
    local text = ELDER[Faction(player)][key]
    local elder = Elder(player)
    if elder then elder:SendUnitSay(text, LANG_UNIVERSAL) end
    Screen(player, text) -- крупно по центру экрана
end

local function SpawnCircle(player, run)
    -- Круг вокруг персонажа: все смотрят в центр и кастуют с поднятыми руками
    local cx, cy, cz, po = player:GetX(), player:GetY(), player:GetZ(), player:GetO()
    local circle = C.CIRCLE[Faction(player)]
    local function place(entry, angle)
        local x = cx + math.cos(angle) * C.CIRCLE_RADIUS
        local y = cy + math.sin(angle) * C.CIRCLE_RADIUS
        local c = Spawn(player, run, entry, x, y, cz, angle + math.pi)
        if c then c:EmoteState(C.EMOTE_CHANNEL) end
        return c
    end
    local elder = place(circle.elder, po) -- старейшина прямо перед персонажем
    if elder then run.elderGuid = elder:GetGUID() end
    for i = 1, C.CIRCLE_COUNT do
        place(circle.member, po + (2 * math.pi) * i / (C.CIRCLE_COUNT + 1))
    end
    return #run.spawns
end

------------------------------------------------------------------------
-- Сцены
------------------------------------------------------------------------
local function BeginScenes(player)
    Cleanup(player)
    local guidLow = player:GetGUIDLow()
    pending[guidLow] = nil
    local run = { spawns = {} }
    runs[guidLow] = run

    -- Сначала круг (в фазе персонажа), потом персонаж и круг уходят в личную фазу
    if SpawnCircle(player, run) == 0 then
        runs[guidLow] = nil
        Sys(player, "Ошибка пролога: круг призыва не создан. GM: примените sql/world/02_prologue.sql и перезапустите worldserver.", "glitch")
        return
    end
    player:SetPhaseMask(C.PHASE, true)

    -- Персонаж: огонёк, «Призрак», обездвижен
    player:SetDisplayId(C.WISP_DISPLAY)
    player:AddAura(C.GHOST_AURA, player)
    player:AddAura(C.ROOT_AURA, player)
    player:SetRooted(true)
    After(player, 3000, function(p) if Run(p) then p:AddAura(C.ROOT_AURA, p); p:SetRooted(true) end end)

    -- Сцена 1. Темнота
    After(player, 1000,  function(p) Screen(p, "Ты помнишь свет фар.") end)
    After(player, 5000,  function(p) Screen(p, "Помнишь, как стало тихо.") end)
    After(player, 9000,  function(p) Screen(p, "Твоя жизнь закончилась.") end)
    After(player, 12000, function(p)
        Sys(p, "Обнаружено: вы мертвы. Это нормально. Продолжаем.")
        Sys(p, "Причина смерти: грузовик. Классика.")
    end)

    -- Сцена 2. Старейшина опускает руки и говорит
    After(player, 15000, function(p)
        local elder = Elder(p); if elder then elder:EmoteState(0) end
        ElderSay(p, "greet")
    end)
    After(player, 21000, function(p) ElderSay(p, "world") end)

    -- Сцена 3. Ритуал завершается
    After(player, 28000, function(p)
        local elder = Elder(p); if elder then elder:EmoteState(C.EMOTE_CHANNEL) end
        ElderSay(p, "ritual")
    end)
    After(player, 32000, function(p)
        EachSpawn(p, function(c) c:EmoteState(0); c:PerformEmote(C.EMOTE_CAST) end)
        Sys(p, "Ритуал призыва завершён. Душа принята миром.", "reward")
    end)
    After(player, 35000, function(p) ElderSay(p, "bye") end)
    After(player, 40000, function(p) Screen(p, "Свет становится ярче…") end)

    -- Сцена 4. Перенос в Шаттрат
    After(player, 43000, function(p)
        Cleanup(p)
        p:RemoveAura(C.ROOT_AURA)
        p:SetRooted(false)
        p:SetPhaseMask(C.PHASE_NORMAL, true)
        rebirth[p:GetGUIDLow()] = true
        p:Teleport(C.HUB.map, C.HUB.x, C.HUB.y, C.HUB.z, C.HUB.o)
    end)
end

-- Перерождение (по прибытии в Шаттрат)
local function OnRebirth(player)
    local guidLow = player:GetGUIDLow()
    rebirth[guidLow] = nil
    DbSetPrologueDone(guidLow, true)

    player:RemoveAura(C.GHOST_AURA)
    player:DeMorph()
    player:CastSpell(player, C.REBIRTH_SPELL, true)
    if player:GetLevel() < 2 then player:SetLevel(2) end
    Sys(player, "Душа обретает тело.", "reward")

    After(player, 2000, function(p)
        Sys(p, "Душа принята. Мир: Азерот. Уровень: " .. p:GetLevel() .. ". Знание истории: 0,5%.")
        Sys(p, "Предупреждение: знания из игры «World of Warcraft» не засчитываются.")
    end)
    After(player, 5000, function(p)
        Sys(p, "Местоположение: Шаттрат, Запределье. Да, это не Азерот. Да, мы в курсе.")
    end)
    After(player, 8000, function(p)
        local text = "Добро пожаловать, дитя другого мира. Свет укроет тебя, пока ты проходишь свой путь."
        local adal = p:GetNearestCreature(200, C.NPC_ADAL)
        if adal then adal:SendUnitWhisper(text, LANG_UNIVERSAL, p) end
        Screen(p, "А'дал: " .. text)
    end)
    After(player, 12000, function(p)
        Sys(p, "Статус: «Призванный». Летописец ещё раскладывает свои свитки. Ожидайте.")
    end)
end

------------------------------------------------------------------------
-- Запуск пролога
------------------------------------------------------------------------
local function AtPlace(player)
    return player:GetMapId() == C.PLACE.map
        and player:GetDistance(C.PLACE.x, C.PLACE.y, C.PLACE.z) < 30
end

local function StartPrologue(player)
    local guidLow = player:GetGUIDLow()
    pending[guidLow] = true
    if player:IsDead() then player:ResurrectPlayer(100) end
    if AtPlace(player) then
        After(player, 1000, BeginScenes)
    else
        player:Teleport(C.PLACE.map, C.PLACE.x, C.PLACE.y, C.PLACE.z, C.PLACE.o)
    end
end

local function OnFirstLogin(_, player)
    local guidLow = player:GetGUIDLow()
    DbEnsureRow(guidLow)
    pending[guidLow] = true
    After(player, 2000, StartPrologue)
end

local function OnLogin(_, player)
    local guidLow = player:GetGUIDLow()
    if pending[guidLow] then return end              -- уже запущено из первого входа
    if DbPrologueState(guidLow) == 0 then
        pending[guidLow] = true
        After(player, 2000, StartPrologue)
    end
end

local function OnMapChange(_, player)
    local guidLow = player:GetGUIDLow()
    if pending[guidLow] and player:GetMapId() == C.PLACE.map then
        After(player, C.SCENE_DELAY, BeginScenes)
    elseif rebirth[guidLow] and player:GetMapId() == C.HUB.map then
        After(player, 1000, OnRebirth)
    end
end

local function OnLogout(_, player)
    -- Вышел посреди пролога: убрать круг и снять эффекты. При следующем входе пролог начнётся заново.
    if Run(player) then
        player:RemoveAura(C.ROOT_AURA)
        player:RemoveAura(C.GHOST_AURA)
        player:SetPhaseMask(C.PHASE_NORMAL, false)
    end
    Cleanup(player)
    local guidLow = player:GetGUIDLow()
    pending[guidLow] = nil
    rebirth[guidLow] = nil
end

------------------------------------------------------------------------
-- GM-команда для теста: .prologue
------------------------------------------------------------------------
local function OnCommand(_, player, command)
    if not player or not command then return end
    command = command:lower():gsub("^%s*%.?", ""):gsub("%s+$", "")
    if command ~= "prologue" then return end
    if player:GetGMRank() < 1 then return end -- аккаунт GM, режим .gm on не нужен
    local guidLow = player:GetGUIDLow()
    DbEnsureRow(guidLow)
    DbSetPrologueDone(guidLow, false)
    Cleanup(player)
    Sys(player, "Пролог перезапущен.")
    StartPrologue(player)
    return false
end

RegisterPlayerEvent(EV_FIRST_LOGIN, OnFirstLogin)
RegisterPlayerEvent(EV_LOGIN, OnLogin)
RegisterPlayerEvent(EV_LOGOUT, OnLogout)
RegisterPlayerEvent(EV_MAP_CHANGE, OnMapChange)
RegisterPlayerEvent(EV_COMMAND, OnCommand)

print("[Chronicles] prologue.lua loaded")
