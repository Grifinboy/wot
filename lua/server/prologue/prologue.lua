--[[
  Хроники Азерота — Пролог «Душа без мира»
  Сценарий: docs/scenario-act1.md, раздел «Пролог».

  Новый персонаж при первом входе переносится на Лунную поляну, к святилищу Ремула,
  в отдельную фазу. Он — огонёк с баффом «Призрак» в центре круга призыва:
    Орда    — таурены-шаманы и Старейшина Тахо Голос Предков,
    Альянс  — ночные эльфы-друиды и Архидруид Лаэлин Зов Луны.
  Старейшина приветствует душу, круг завершает ритуал, душа возрождается в Шаттрате.

  Расстановка круга берётся из сцены lua/server/scenes/prologue_horde.scene / prologue_alliance.scene
  (собирается в игре редактором .scene). Если файла сцены нет, круг строится автоматически
  из стандартных NPC игры (тауренов-шаманов и эльфов-друидов), без SQL.

  Нужно:
    sql/characters/00_chronicles_schema.sql    (acore_characters)

  GM-команда для теста: .prologue  — запустить пролог текущим персонажем заново.
]]

local C = {
    -- Лунная поляна, святилище Ремула (game_tele ShrineOfRemulos)
    PLACE = { map = 1, x = 7841.73, y = -2209.34, z = 471.118, o = 5.23693 },
    -- Шаттрат, Терраса Света
    HUB   = { map = 530, x = -1838.16, y = 5301.79, z = -12.428, o = 1.7673 },

    -- Личная фаза пролога. Пока выключена: прямая смена фазы игрока в AzerothCore не срабатывает
    -- (фазой игрока управляют ауры), и круг становился невидимым. Вернём через ауру фазы.
    USE_PHASE    = false,
    PHASE        = 1024,
    PHASE_NORMAL = 1,

    SCENE = { horde = "prologue_horde", alliance = "prologue_alliance" },
    -- Запасной круг, если файла сцены нет: стандартные NPC игры, внешний вид меняется на лету
    CIRCLE = {
        horde    = { entry = 3030, displays = { 2123, 2102, 2082, 10180 }, elder = 3816 }, -- таурены-шаманы
        alliance = { entry = 4217, displays = { 1732, 2250, 2255, 3300 },  elder = 2261 }, -- эльфы-друиды
    },
    CIRCLE_COUNT  = 6,    -- заклинателей в круге (плюс старейшина перед персонажем)
    CIRCLE_RADIUS = 6,

    EMOTE_CHANNEL = 468,  -- EMOTE_STATE_SPELL_CHANNEL_OMNI: каст с поднятыми руками
    EMOTE_CAST    = 463,  -- EMOTE_ONESHOT_SPELL_CAST_OMNI: короткий каст (финал ритуала)

    GHOST_AURA    = 9036, -- бафф «Призрак»
    ROOT_AURA     = 42716,-- обездвиживание без визуала (Self Root Forever)
    WISP_DISPLAY  = 10045,-- персонаж — огонёк до перерождения
    RESURRECT_SPELL = 24173, -- заклинание наставницы: воскрешение души в круге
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
local run_target = {} -- [guidLow] = точка сцены (карта, координаты), куда переносится персонаж

------------------------------------------------------------------------
-- Тексты
------------------------------------------------------------------------
local ELDER = {
    horde = {
        dark1  = "Ты помнишь свет фар?",
        dark2  = "Помнишь, как стало тихо?",
        dark3  = "Твоя жизнь закончилась. Но мы позвали тебя сюда.",
        greet  = "Добро пожаловать, душа! Мы рады тебе! И надеемся, ты нам поможешь!",
        world  = "Этот мир зовётся Азерот. Его память истекает кровью, и предки привели тебя, чтобы ты её запомнил.",
        ritual = "Духи предков! Примите эту душу и дайте ей путь!",
        bye    = "Ты снова жив. Иди к свету, он проведёт тебя дальше. Мы ещё встретимся.",
    },
    alliance = {
        dark1  = "Ты помнишь свет фар?",
        dark2  = "Помнишь, как стало тихо?",
        dark3  = "Твоя жизнь закончилась. Но мы позвали тебя сюда.",
        greet  = "Добро пожаловать, душа! Мы рады тебе! И надеемся, ты нам поможешь!",
        world  = "Этот мир зовётся Азерот. Его память истекает кровью, и Элуна привела тебя, чтобы ты её запомнил.",
        ritual = "Элуна, озари эту душу и дай ей путь!",
        bye    = "Ты снова жив. Иди к свету, он проведёт тебя дальше. Мы ещё встретимся.",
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
    if Chronicles and Chronicles.Scenes then
        Chronicles.Scenes.Despawn(player, run.spawns) -- NPC и объекты сцены
    end
    runs[player:GetGUIDLow()] = nil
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
    if elder then
        elder:ToCreature():SendUnitSay(text, LANG_UNIVERSAL) -- облачко над головой и строка в чате
    else
        Screen(player, text)                    -- запасной вариант, если старшего нет
    end
end

local function DefaultScene(player)
    -- Круг вокруг точки PLACE: старший прямо перед персонажем, остальные по кругу, все лицом в центр
    local a = C.PLACE
    local circle = C.CIRCLE[Faction(player)]
    local data = { id = "default", map = a.map, anchor = { x = a.x, y = a.y, z = a.z, o = a.o }, npcs = {}, objects = {} }
    local function add(display, ang, tag, scale)
        table.insert(data.npcs, {
            entry = circle.entry, display = display, scale = scale, tag = tag, emote = C.EMOTE_CHANNEL,
            x = a.x + math.cos(ang) * C.CIRCLE_RADIUS, y = a.y + math.sin(ang) * C.CIRCLE_RADIUS, z = a.z,
            o = ang + math.pi,
        })
    end
    add(circle.elder, a.o, "elder", 1.1)
    for i = 1, C.CIRCLE_COUNT do
        add(circle.displays[(i - 1) % #circle.displays + 1], a.o + (2 * math.pi) * i / (C.CIRCLE_COUNT + 1))
    end
    return data
end

local function PrologueScene(player)
    local Scenes = Chronicles and Chronicles.Scenes
    local id = C.SCENE[Faction(player)]
    if Scenes and Scenes.Exists(id) then
        local data, err = Scenes.Load(id)
        if data and data.anchor then return data end
        print("[Chronicles] prologue: сцена " .. id .. " не читается: " .. tostring(err))
    end
    return DefaultScene(player)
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

    -- Круг из сцены (или запасной), сразу в личной фазе; затем туда же переходит персонаж
    local Scenes = Chronicles and Chronicles.Scenes
    if not Scenes then
        runs[guidLow] = nil
        Sys(player, "Ошибка пролога: модуль сцен не загружен (core/scenes.lua).", "glitch")
        return
    end
    local res = Scenes.Spawn(player, PrologueScene(player), C.USE_PHASE and C.PHASE or nil)
    run.spawns = res.guids
    run.elderGuid = res.tags.elder or res.guids[1]
    if #run.spawns == 0 then
        runs[guidLow] = nil
        Sys(player, "Ошибка пролога: круг призыва не создан, подробности в консоли worldserver.", "glitch")
        return
    end
    if C.USE_PHASE then player:SetPhaseMask(C.PHASE, true) end

    -- Персонаж: огонёк, «Призрак», обездвижен
    player:SetDisplayId(C.WISP_DISPLAY)
    player:AddAura(C.GHOST_AURA, player)
    player:AddAura(C.ROOT_AURA, player)
    player:SetRooted(true)
    After(player, 3000, function(p) if Run(p) then p:AddAura(C.ROOT_AURA, p); p:SetRooted(true) end end)

    -- Сцена 1. Наставница напоминает душе, что с ней случилось
    After(player, 1000,  function(p) ElderSay(p, "dark1") end)
    After(player, 5000,  function(p) ElderSay(p, "dark2") end)
    After(player, 9000,  function(p) ElderSay(p, "dark3") end)
    After(player, 12000, function(p)
        Sys(p, "Обнаружено: вы мертвы. Это нормально. Продолжаем.")
        Sys(p, "Причина смерти: грузовик. Классика.")
    end)

    -- Сцена 2. Старейшина опускает руки и говорит
    After(player, 15000, function(p)
        local elder = Elder(p); if elder then elder:ToCreature():EmoteState(0) end
        ElderSay(p, "greet")
    end)
    After(player, 21000, function(p) ElderSay(p, "world") end)

    -- Сцена 3. Ритуал завершается
    After(player, 28000, function(p)
        local elder = Elder(p); if elder then elder:ToCreature():EmoteState(C.EMOTE_CHANNEL) end
        ElderSay(p, "ritual")
    end)
    -- Сцена 4. Наставница воскрешает душу
    After(player, 32000, function(p)
        EachSpawn(p, function(o) local c = o:ToCreature(); if c then c:EmoteState(0); c:PerformEmote(C.EMOTE_CAST) end end)
        local elder = Elder(p)
        if elder then elder:ToCreature():CastSpell(p, C.RESURRECT_SPELL, true) end
    end)
    After(player, 34000, function(p)
        local guidLow = p:GetGUIDLow()
        DbSetPrologueDone(guidLow, true)
        p:RemoveAura(C.GHOST_AURA)
        p:RemoveAura(C.ROOT_AURA)
        p:SetRooted(false)
        p:DeMorph()
        if p:GetLevel() < 2 then p:SetLevel(2) end
        Sys(p, "Душа обретает тело.")
        Sys(p, "Ритуал призыва завершён. Мир: Азерот. Уровень: " .. p:GetLevel() .. ". Знание истории: 0,5%.")
    end)
    After(player, 37000, function(p) ElderSay(p, "bye") end)
    After(player, 41000, function(p)
        Sys(p, "Предупреждение: знания из игры «World of Warcraft» не засчитываются.")
    end)

    -- Сцена 5. Свет переносит в Шаттрат
    After(player, 45000, function(p)
        Cleanup(p)
        if C.USE_PHASE then p:SetPhaseMask(C.PHASE_NORMAL, true) end
        rebirth[p:GetGUIDLow()] = true
        p:Teleport(C.HUB.map, C.HUB.x, C.HUB.y, C.HUB.z, C.HUB.o)
    end)
end

-- Прибытие в Шаттрат
local function OnRebirth(player)
    rebirth[player:GetGUIDLow()] = nil
    After(player, 2000, function(p)
        Sys(p, "Местоположение: Шаттрат, Запределье. Да, это не Азерот. Да, мы в курсе.")
    end)
    After(player, 8000, function(p)
        local text = "Добро пожаловать, дитя другого мира. Свет укроет тебя, пока ты проходишь свой путь."
        local adal = p:GetNearestCreature(200, C.NPC_ADAL)
        if adal then adal:SendUnitWhisper(text, LANG_UNIVERSAL, p) end
    end)
    After(player, 12000, function(p)
        Sys(p, "Статус: «Призванный». Летописец ещё раскладывает свои свитки. Ожидайте.")
    end)
end

------------------------------------------------------------------------
-- Запуск пролога
------------------------------------------------------------------------
local function AtPlace(player, a)
    return player:GetMapId() == a.map and player:GetDistance(a.x, a.y, a.z) < 30
end

local function StartPrologue(player)
    local guidLow = player:GetGUIDLow()
    pending[guidLow] = true
    if player:IsDead() then player:ResurrectPlayer(100) end
    local scene = PrologueScene(player)
    local a = { map = scene.map, x = scene.anchor.x, y = scene.anchor.y, z = scene.anchor.z, o = scene.anchor.o }
    run_target[guidLow] = a
    if AtPlace(player, a) then
        After(player, 1000, BeginScenes)
    else
        player:Teleport(a.map, a.x, a.y, a.z, a.o)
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
    local target = run_target[guidLow]
    if pending[guidLow] and target and player:GetMapId() == target.map then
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
        if C.USE_PHASE then player:SetPhaseMask(C.PHASE_NORMAL, false) end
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
