--[[
  Хроники Азерота — Пролог «Душа без мира»
  Сценарий: docs/scenario-act1.md, раздел «Пролог».

  Новый персонаж при первом входе попадает в Кузню Душ (карта 632),
  видит сцену смерти, слышит Голос, проходит испытание и возрождается
  в Шаттрате на Террасе Света.

  Нужно:
    sql/world/02_prologue_forge_of_souls.sql   (acore_world)
    sql/characters/00_chronicles_schema.sql    (acore_characters)

  GM-команда для теста: .prologue  — запустить пролог текущим персонажем заново.
]]

local C = {
    MAP = 632,
    ENTRY = { x = 4922.86, y = 2175.63, z = 638.734, o = 2.00355 },  -- вход в Кузню Душ
    HUB   = { map = 530, x = -1838.16, y = 5301.79, z = -12.428, o = 1.7673 }, -- Шаттрат, Терраса Света

    NPC_SOUL  = 9100002,
    NPC_BOSS  = 9100003,
    NPC_ADAL  = 18481,
    -- Круг призыва: у Орды таурены-шаманы, у Альянса ночные эльфы-друиды
    CIRCLE = {
        horde    = { member = 9100005, elder = 9100006 }, -- шаманы круга, Старейшина Тахо Голос Предков
        alliance = { member = 9100007, elder = 9100008 }, -- друиды круга, Архидруид Лаэлин Зов Луны
    },

    CIRCLE_COUNT  = 6,    -- шаманов в круге (плюс старейшина перед персонажем)
    CIRCLE_RADIUS = 6,
    EMOTE_CHANNEL = 468,  -- EMOTE_STATE_SPELL_CHANNEL_OMNI: каст с поднятыми руками

    -- Бафф «Призрак» (9036, виден на панели баффов) в начале пролога, снимается перед испытанием
    GHOST_AURAS = { 9036 },
    SCENE_DELAY = 4000,   -- пауза после переноса: клиент должен выйти из экрана загрузки
    BOSS_SPELL  = 686,    -- Стрела Тьмы (ранг 1), каст мгновенный (triggered)
    REBIRTH_SPELL = 635,  -- Свет небес (ранг 1): визуальная вспышка при перерождении

    SOULS_COUNT = 3,
    -- Здоровье задаётся скриптом при появлении: менять можно без перезапуска (reload ale)
    HP_SOUL = 30,
    HP_BOSS = 90,
    -- Модели тоже задаются скриптом (база может быть не обновлена): { модель, размер }
    LOOK = {
        [9100002] = { 1825, 1 },     -- Бесформенная душа: призрачный огонёк
        [9100003] = { 17607, 0.6 },  -- Расколотая душа: древний огонёк (модель сама по себе крупная)
    },
    BOSS_SPELL_EVERY = 10000, -- мс между Стрелами Тьмы
    WISP_DISPLAY = 10045, -- персонаж в прологе — огонёк (как душа ночного эльфа после смерти)
}

local EV_LOGIN, EV_LOGOUT, EV_KILLED_BY_CREATURE = 3, 4, 8
local EV_MAP_CHANGE, EV_FIRST_LOGIN, EV_COMMAND = 28, 30, 42
local CREATURE_EV_DIED = 4
local LANG_UNIVERSAL = 0
local TEAM_HORDE = 1
local SUMMON_CORPSE_TIMED = 6

-- Состояние: по персонажу (guid low) и по инстансу (instance id)
local pending = {}   -- [guidLow] = true, если пролог должен начаться при входе на карту 632
local rebirth = {}   -- [guidLow] = true, если персонаж летит в Шаттрат после пролога
local runs    = {}   -- [instanceId] = { owner, stage, spawns = {guid...}, soulsLeft, bossGuid, voiceGuid }

------------------------------------------------------------------------
-- Тексты
------------------------------------------------------------------------
local SYS = "|cff33ccff[Система]|r "

local function Sys(player, text, style)
    if Chronicles and Chronicles.System then
        Chronicles.System(player, text, style)
    else
        player:SendBroadcastMessage(SYS .. text)
    end
end

local function Screen(player, text)
    player:SendAreaTriggerMessage(text)
end

local ELDER = {
    horde = {
        greet = "Добро пожаловать, душа! Мы рады тебе! И надеемся, ты нам поможешь!",
        world = "Этот мир зовётся Азерот. Его память истекает кровью, и предки привели тебя, чтобы ты её запомнил.",
        fight = "Тени почуяли тебя! Сражайся, душа, мы держим круг!",
        boss  = "Осторожно! Большая тень! Она хочет забрать твой свет!",
        win   = "Ты справился. Предки видели это. Иди к свету, он проведёт тебя дальше.",
    },
    alliance = {
        greet = "Добро пожаловать, душа! Мы рады тебе! И надеемся, ты нам поможешь!",
        world = "Этот мир зовётся Азерот. Его память истекает кровью, и Элуна привела тебя, чтобы ты её запомнил.",
        fight = "Тени почуяли тебя! Сражайся, душа, круг не разомкнётся!",
        boss  = "Берегись! Большая тень! Она хочет погасить твой свет!",
        win   = "Ты справился. Элуна видела это. Иди к свету, он проведёт тебя дальше.",
    },
}

local function Faction(player)
    return (player:GetTeam() == TEAM_HORDE) and "horde" or "alliance"
end

local function Line(player, key)
    return ELDER[Faction(player)][key]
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

local function DbAddDeath(guidLow)
    CharDBExecute("UPDATE chronicle_character SET deaths = deaths + 1 WHERE guid = " .. guidLow)
end

------------------------------------------------------------------------
-- Вспомогательное
------------------------------------------------------------------------
local function After(player, ms, fn)
    -- Таймер на персонаже. В колбэке используем только переданный объект:
    -- ссылки на объекты между событиями в ALE недействительны.
    player:RegisterEvent(function(_, _, _, p) if p and p:IsInWorld() then fn(p) end end, ms, 1)
end

local function Ahead(player, dist, side)
    local o = player:GetO()
    local x = player:GetX() + math.cos(o) * dist + math.cos(o + math.pi / 2) * (side or 0)
    local y = player:GetY() + math.sin(o) * dist + math.sin(o + math.pi / 2) * (side or 0)
    return x, y, player:GetZ(), o + math.pi
end

local function GetUnit(player, guid)
    if not guid then return nil end
    return player:GetMap():GetWorldObject(guid)
end

local function Cleanup(player, run)
    if not run then return end
    for _, guid in ipairs(run.spawns) do
        local c = GetUnit(player, guid)
        if c then c:DespawnOrUnsummon(0) end
    end
    run.spawns = {}
end

local function Spawn(player, run, entry, x, y, z, o)
    local c = player:SpawnCreature(entry, x, y, z, o, SUMMON_CORPSE_TIMED, 15000)
    if not c then return nil end
    table.insert(run.spawns, c:GetGUID())
    local look = C.LOOK[entry]
    if look then c:SetDisplayId(look[1]); c:SetScale(look[2]) end
    local hp = (entry == C.NPC_SOUL and C.HP_SOUL) or (entry == C.NPC_BOSS and C.HP_BOSS) or nil
    if hp then c:SetMaxHealth(hp); c:SetHealth(hp) end
    return c
end

local function ElderSay(player, run, text)
    -- Старейшина говорит (облачко + чат), слова дублируются крупно по центру экрана
    local elder = GetUnit(player, run.elderGuid)
    if elder then elder:SendUnitSay(text, LANG_UNIVERSAL) end
    Screen(player, text)
end

local function SpawnCircle(player, run)
    -- Круг шаманов вокруг персонажа, все смотрят в центр и кастуют с поднятыми руками
    local cx, cy, cz, po = player:GetX(), player:GetY(), player:GetZ(), player:GetO()
    local function place(entry, angle)
        local x = cx + math.cos(angle) * C.CIRCLE_RADIUS
        local y = cy + math.sin(angle) * C.CIRCLE_RADIUS
        local c = Spawn(player, run, entry, x, y, cz, angle + math.pi)
        if c then c:EmoteState(C.EMOTE_CHANNEL) end
        return c
    end
    local circle = C.CIRCLE[Faction(player)]
    local elder = place(circle.elder, po) -- старейшина прямо перед персонажем
    if elder then run.elderGuid = elder:GetGUID() end
    for i = 1, C.CIRCLE_COUNT do
        place(circle.member, po + (2 * math.pi) * i / (C.CIRCLE_COUNT + 1))
    end
end

local function ElderEmote(player, run, state)
    local elder = GetUnit(player, run.elderGuid)
    if elder then elder:EmoteState(state) end
end

local function SetGhost(player, on)
    for _, spell in ipairs(C.GHOST_AURAS) do
        if on then player:AddAura(spell, player) else player:RemoveAura(spell) end
    end
end

------------------------------------------------------------------------
-- Сцены
------------------------------------------------------------------------
local StartTrial, StartBoss, FinishPrologue

local function BeginScenes(player)
    local iid = player:GetInstanceId()
    local guidLow = player:GetGUIDLow()
    Cleanup(player, runs[iid])

    local run = { owner = guidLow, stage = 1, spawns = {}, soulsLeft = 0 }
    runs[iid] = run
    pending[guidLow] = nil

    -- Сцена 1. Темнота
    SetGhost(player, true)
    player:SetDisplayId(C.WISP_DISPLAY)
    player:SetRooted(true)
    After(player, 3000, function(p) if runs[p:GetInstanceId()] and runs[p:GetInstanceId()].stage == 1 then p:SetRooted(true) end end)
    SpawnCircle(player, run)

    local t = 1000
    After(player, t,         function(p) Screen(p, "Ты помнишь свет фар.") end)
    After(player, t + 4000,  function(p) Screen(p, "Помнишь, как стало тихо.") end)
    After(player, t + 8000,  function(p) Screen(p, "Твоя жизнь закончилась.") end)
    After(player, t + 11000, function(p)
        Sys(p, "Обнаружено: вы мертвы. Это нормально. Продолжаем.")
        Sys(p, "Причина смерти: грузовик. Классика.")
    end)

    -- Сцена 2. Старейшина опускает руки и говорит
    After(player, t + 14000, function(p) local r = runs[p:GetInstanceId()]; if r then ElderEmote(p, r, 0); ElderSay(p, r, Line(p, "greet")) end end)
    After(player, t + 20000, function(p) local r = runs[p:GetInstanceId()]; if r then ElderSay(p, r, Line(p, "world")) end end)

    -- Сцена 3. Испытание
    After(player, t + 29000, function(p) StartTrial(p) end)
end

StartTrial = function(player)
    local run = runs[player:GetInstanceId()]
    if not run or run.stage ~= 1 then return end
    run.stage = 2

    SetGhost(player, false)
    player:SetRooted(false)
    ElderSay(player, run, Line(player, "fight"))
    Sys(player, "Душа пробуждается. Из стен выходит что-то голодное.")

    run.soulsLeft = C.SOULS_COUNT
    for i = 1, C.SOULS_COUNT do
        local x, y, z, o = Ahead(player, 12, (i - 2) * 4)
        local soul = Spawn(player, run, C.NPC_SOUL, x, y, z, o)
        if soul then soul:AttackStart(player) end
    end
    After(player, 2500, function(p) Sys(p, "Получена способность. Нажмите «1». Да, вот так.") end)
end

StartBoss = function(player)
    local run = runs[player:GetInstanceId()]
    if not run or run.stage ~= 2 then return end
    run.stage = 3

    ElderSay(player, run, Line(player, "boss"))
    Sys(player, "Внимание: обнаружен крупный фрагмент. Рекомендация: не стоять на месте.")
    local x, y, z, o = Ahead(player, 10)
    local boss = Spawn(player, run, C.NPC_BOSS, x, y, z, o)
    if not boss then return end
    run.bossGuid = boss:GetGUID()
    boss:SendUnitYell("Ты… тёплый. Отдай мне это тепло!", LANG_UNIVERSAL)
    boss:AttackStart(player)
    -- Простая механика: раз в BOSS_SPELL_EVERY мгновенная Стрела Тьмы по цели
    boss:RegisterEvent(function(_, _, _, b)
        if b and b:IsAlive() and b:IsInCombat() then
            local victim = b:GetVictim()
            if victim then b:CastSpell(victim, C.BOSS_SPELL, true) end
        end
    end, C.BOSS_SPELL_EVERY, 0)
end

FinishPrologue = function(player)
    local iid = player:GetInstanceId()
    local run = runs[iid]
    if not run or run.stage ~= 3 then return end
    run.stage = 4

    ElderSay(player, run, Line(player, "win"))
    Sys(player, "Испытание пройдено. Душа стабилизирована.", "reward")
    After(player, 3000, function(p) Screen(p, "Свет становится ярче…") end)
    After(player, 6000, function(p)
        local r = runs[p:GetInstanceId()]
        Cleanup(p, r)
        runs[p:GetInstanceId()] = nil
        rebirth[p:GetGUIDLow()] = true
        p:Teleport(C.HUB.map, C.HUB.x, C.HUB.y, C.HUB.z, C.HUB.o)
    end)
end

-- Сцена 4. Перерождение (вызывается по прибытии в Шаттрат)
local function OnRebirth(player)
    local guidLow = player:GetGUIDLow()
    rebirth[guidLow] = nil
    DbSetPrologueDone(guidLow, true)

    player:DeMorph()
    player:CastSpell(player, C.REBIRTH_SPELL, true)
    if player:GetLevel() < 2 then player:SetLevel(2) end
    Sys(player, "Душа обретает тело.", "reward")

    After(player, 1500, function(p)
        Sys(p, "Душа принята. Мир: Азерот. Уровень: " .. p:GetLevel() .. ". Знание истории: 0,5%.")
        Sys(p, "Предупреждение: знания из игры «World of Warcraft» не засчитываются.")
    end)
    After(player, 4500, function(p)
        Sys(p, "Местоположение: Шаттрат, Запределье. Да, это не Азерот. Да, мы в курсе.")
    end)
    After(player, 7000, function(p)
        local adal = p:GetNearestCreature(200, C.NPC_ADAL)
        local text = "Добро пожаловать, дитя другого мира. Свет укроет тебя, пока ты проходишь свой путь."
        if adal then adal:SendUnitWhisper(text, LANG_UNIVERSAL, p) end
        Screen(p, "А'дал: " .. text)
    end)
    After(player, 11000, function(p)
        Sys(p, "Статус: «Призванный». Летописец ещё раскладывает свои свитки. Ожидайте.")
    end)
end

------------------------------------------------------------------------
-- Запуск пролога
------------------------------------------------------------------------
local function StartPrologue(player)
    local guidLow = player:GetGUIDLow()
    pending[guidLow] = true
    if player:IsDead() then player:ResurrectPlayer(100) end
    if player:GetMapId() == C.MAP then
        BeginScenes(player)
    else
        player:Teleport(C.MAP, C.ENTRY.x, C.ENTRY.y, C.ENTRY.z, C.ENTRY.o)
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
    if player:GetMapId() == C.MAP and pending[guidLow] then
        After(player, C.SCENE_DELAY, BeginScenes)
    elseif rebirth[guidLow] and player:GetMapId() == C.HUB.map then
        After(player, 1000, OnRebirth)
    end
end

local function OnLogout(_, player)
    local guidLow = player:GetGUIDLow()
    pending[guidLow] = nil
    rebirth[guidLow] = nil
end

------------------------------------------------------------------------
-- Бой
------------------------------------------------------------------------
local function OnSoulDied(_, creature)
    local run = runs[creature:GetInstanceId()]
    if not run or run.stage ~= 2 then return end
    run.soulsLeft = run.soulsLeft - 1
    if run.soulsLeft <= 0 then
        local player = GetPlayerByGUID(GetPlayerGUID(run.owner))
        if player then After(player, 3000, StartBoss) end
    end
end

local function OnBossDied(_, creature)
    local run = runs[creature:GetInstanceId()]
    if not run then return end
    local player = GetPlayerByGUID(GetPlayerGUID(run.owner))
    if player then After(player, 2000, FinishPrologue) end
end

local function OnKilledByCreature(_, killer, player)
    if player:GetMapId() ~= C.MAP then return end
    local run = runs[player:GetInstanceId()]
    if not run then return end
    DbAddDeath(player:GetGUIDLow())
    run.deaths = (run.deaths or 0) + 1
    local total = run.deaths + 1 -- первая смерть была ещё в нашем мире
    After(player, 3000, function(p)
        p:ResurrectPlayer(100)
        p:SetDisplayId(C.WISP_DISPLAY)
        Sys(p, "Вы умерли снова. Статистика смертей: " .. total .. ". Средний показатель призванных: 1,3.")
        Sys(p, "Хорошая новость: здесь это не считается.")
        local r = runs[p:GetInstanceId()]
        if not r then return end
        for _, guid in ipairs(r.spawns) do
            local c = GetUnit(p, guid)
            local e = c and c:GetEntry()
            if c and c:IsAlive() and (e == C.NPC_SOUL or e == C.NPC_BOSS) then c:AttackStart(p) end
        end
    end)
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
    Sys(player, "Пролог перезапущен.")
    StartPrologue(player)
    return false
end

RegisterPlayerEvent(EV_FIRST_LOGIN, OnFirstLogin)
RegisterPlayerEvent(EV_LOGIN, OnLogin)
RegisterPlayerEvent(EV_LOGOUT, OnLogout)
RegisterPlayerEvent(EV_MAP_CHANGE, OnMapChange)
RegisterPlayerEvent(EV_KILLED_BY_CREATURE, OnKilledByCreature)
RegisterPlayerEvent(EV_COMMAND, OnCommand)
RegisterCreatureEvent(C.NPC_SOUL, CREATURE_EV_DIED, OnSoulDied)
RegisterCreatureEvent(C.NPC_BOSS, CREATURE_EV_DIED, OnBossDied)

print("[Chronicles] prologue.lua loaded")
