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
    -- Куда переносит после пролога: точка телепорта с этим именем (сохраняется в игре: .tele add ChroniclesHub
    -- или вкладка «Телепорт» билдера). Если её нет — Шаттрат, Терраса Света.
    HUB_TELE = "ChroniclesHub",
    HUB   = { map = 530, x = -1863.216, y = 5428.882, z = -9.705, o = 2.125 }, -- Шаттрат, Терраса Света (точка от GM)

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

    -- «Призрак» (8326): тот же эффект, что у призрака после смерти, и видимая иконка над миникартой.
    -- 9036 тоже «Призрак», но он пассивный, а пассивные ауры ядро клиенту не отправляет — иконки не было.
    GHOST_AURA    = 8326,
    ROOT_AURA     = 42716,-- обездвиживание без визуала (Self Root Forever)
    WISP_DISPLAY  = 10045,-- персонаж — огонёк до перерождения
    RESURRECT_SPELL = 24173, -- заклинание наставницы: воскрешение души в круге

    SCENE_DELAY   = 4000, -- пауза после переноса: клиент должен выйти из экрана загрузки
    -- Речь наставницы: "player" — «как игрок» (белый текст, как /с: «Старейшина Тахо говорит: …»),
    -- "npc" — обычная речь NPC (жёлтая)
    SPEECH = "bubble", -- "bubble" — облачко над NPC; "player" — белым без облачка; "npc" — штатно ядром
    ELDER_NAME = { horde = "Старейшина Тахо", alliance = "Архидруид Лаэлин" },
    ELDER_LOOK = { horde = { race = 6, gender = 0, class = 7 }, alliance = { race = 4, gender = 1, class = 11 } },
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
        dark1  = "Тише, душа. Твой прежний путь окончен.",
        dark2  = "Ты пришла издалека, из мира, которого нет на наших картах.",
        dark3  = "Предки услышали тебя в пустоте и привели к нам.",
        greet  = "Добро пожаловать на Лунную поляну. Здесь земля помнит каждого, кто ступал по ней.",
        world  = "Этот мир зовётся Азерот. Его память меркнет, и кто-то переписывает её страницы.",
        ritual = "Духи предков, Мать-Земля! Дайте этой душе тело и путь!",
        bye    = "Дыши, дитя. Ты снова живёшь. Иди за светом, он приведёт тебя туда, где тебя ждут.",
    },
    alliance = {
        dark1  = "Тише, душа. Твой прежний путь окончен.",
        dark2  = "Ты пришла издалека, из мира под чужими звёздами.",
        dark3  = "Элуна услышала тебя во тьме и привела к нам.",
        greet  = "Добро пожаловать на Лунную поляну. Под этой луной не бывает чужих.",
        world  = "Этот мир зовётся Азерот. Его память меркнет, и кто-то переписывает её страницы.",
        ritual = "Элуна, Мать-Луна! Даруй этой душе тело и путь!",
        bye    = "Дыши, дитя. Ты снова живёшь. Иди за светом, он приведёт тебя туда, где тебя ждут.",
    },
}

local forceFaction = {} -- [guidLow] = "horde"|"alliance": GM-проверка чужой сцены (.prologue alliance)

local function Faction(player)
    local f = forceFaction[player:GetGUIDLow()]
    if f then return f end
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

-- Таймер на существе: колбэк получает само существо, искать его по GUID не нужно
local function On(c, ms, fn)
    c:RegisterEvent(function(_, _, _, cr) if cr then fn(cr) end end, ms, 1)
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
local HubPoint, OnRebirth -- объявлены ниже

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
    -- Всё, что делают NPC (реплики, анимации, воскрешение), планируется на них самих в момент появления
    local lines = ELDER[Faction(player)]
    local elder, elderData, members = nil, nil, {}
    local res = Scenes.Spawn(player, PrologueScene(player), C.USE_PHASE and C.PHASE or nil, function(c, e)
        if e.tag == "elder" and not elder then elder, elderData = c, e else table.insert(members, c) end
    end)
    run.spawns = res.guids
    if #run.spawns == 0 then
        runs[guidLow] = nil
        Sys(player, "Ошибка пролога: круг призыва не создан, подробности в консоли worldserver.", "glitch")
        return
    end
    if not elder then
        elder = table.remove(members, 1)
        print("[Chronicles] prologue: в сцене нет NPC с меткой elder, говорит первый NPC")
    end
    if C.USE_PHASE then player:SetPhaseMask(C.PHASE, true) end
    -- Наставница «живая»: с ней можно поговорить в /с во время пролога (если задан ключ API)
    if Chronicles.Ai and not (elderData and elderData.ai) then Chronicles.Ai.Enable(elder, "elder_" .. Faction(player)) end

    local function soul() return GetPlayerByGUID(GetPlayerGUID(guidLow)) end
    local fac = Faction(player)
    local elderName = (elderData and elderData.name) or C.ELDER_NAME[fac]
    local function say(key)
        return function(c)
            if C.SPEECH == "bubble" then
                Scenes.SayBubble(c, lines[key], elderName)
            elseif C.SPEECH == "player" then
                Scenes.SayAsPlayer(c, lines[key], elderName, C.ELDER_LOOK[fac]) -- «Имя говорит: …» белым
            else
                c:SendUnitSay(lines[key], LANG_UNIVERSAL)
            end
        end
    end

    -- Наставница
    On(elder, 1000,  say("dark1"))
    On(elder, 5000,  say("dark2"))
    On(elder, 9000,  say("dark3"))
    On(elder, 15000, function(c) c:EmoteState(0); say("greet")(c) end)            -- опускает руки
    On(elder, 21000, say("world"))
    On(elder, 28000, function(c) c:EmoteState(C.EMOTE_CHANNEL); say("ritual")(c) end)
    On(elder, 32000, function(c)                                                   -- воскрешение
        c:EmoteState(0); c:PerformEmote(C.EMOTE_CAST)
        local p = soul()
        if p then c:CastSpell(p, C.RESURRECT_SPELL, true) end
    end)
    On(elder, 37000, say("bye"))
    -- Остальной круг: финальный каст вместе с наставницей
    for _, m in ipairs(members) do
        On(m, 32000, function(c) c:EmoteState(0); c:PerformEmote(C.EMOTE_CAST) end)
    end
    -- Страховка: круг исчезает сам, даже если персонаж вышел из игры
    for _, c in ipairs(members) do On(c, 50000, function(cr) cr:DespawnOrUnsummon(0) end) end
    On(elder, 50000, function(cr) cr:DespawnOrUnsummon(0) end)

    -- Персонаж: огонёк, «Призрак», обездвижен
    player:SetDisplayId(C.WISP_DISPLAY)
    player:AddAura(C.GHOST_AURA, player)
    player:AddAura(C.ROOT_AURA, player)
    player:SetRooted(true)
    -- Повтор через 3 с: сразу после загрузки клиент иногда теряет ауры и внешний вид
    After(player, 3000, function(p)
        if not Run(p) then return end
        p:SetDisplayId(C.WISP_DISPLAY)
        if not p:HasAura(C.GHOST_AURA) then p:AddAura(C.GHOST_AURA, p) end
        p:AddAura(C.ROOT_AURA, p); p:SetRooted(true)
    end)
    After(player, 34000, function(p)
        DbSetPrologueDone(p:GetGUIDLow(), true)
        p:RemoveAura(C.GHOST_AURA)
        p:RemoveAura(C.ROOT_AURA)
        p:SetRooted(false)
        p:DeMorph()
        if p:GetLevel() < 2 then p:SetLevel(2) end
    end)

    -- Свет переносит в Шаттрат
    After(player, 45000, function(p)
        Cleanup(p)
        if C.USE_PHASE then p:SetPhaseMask(C.PHASE_NORMAL, true) end
        rebirth[p:GetGUIDLow()] = true
        local h = HubPoint()
        local sameMap = (p:GetMapId() == h.map)
        p:Teleport(h.map, h.x, h.y, h.z, h.o)
        if sameMap then After(p, 2000, OnRebirth) end -- на той же карте события смены карты не будет
    end)
end

-- Точка после пролога: из game_tele (ChroniclesHub), иначе Шаттрат
HubPoint = function()
    local q = WorldDBQuery("SELECT map, position_x, position_y, position_z, orientation FROM game_tele WHERE name = '" .. C.HUB_TELE .. "' LIMIT 1")
    if q then
        return { map = q:GetUInt32(0), x = q:GetFloat(1), y = q:GetFloat(2), z = q:GetFloat(3), o = q:GetFloat(4) }
    end
    return C.HUB
end
Chronicles = Chronicles or {}
Chronicles.HubPoint = function() return HubPoint() end -- для других модулей (Хранитель Хроник)

-- Прибытие в Шаттрат
OnRebirth = function(player)
    rebirth[player:GetGUIDLow()] = nil
    forceFaction[player:GetGUIDLow()] = nil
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
    elseif player:GetMapId() == a.map then
        -- Перенос в пределах той же карты не вызывает событие смены карты: запускаем сцену сами
        player:Teleport(a.map, a.x, a.y, a.z, a.o)
        After(player, 2500, function(p) if pending[p:GetGUIDLow()] then BeginScenes(p) end end)
    else
        player:Teleport(a.map, a.x, a.y, a.z, a.o) -- сцена начнётся по событию смены карты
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
    elseif rebirth[guidLow] then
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
    local word, arg = command:match("^(%S+)%s*(%S*)")
    if word ~= "prologue" then return end
    if player:GetGMRank() < 1 then return end -- аккаунт GM, режим .gm on не нужен
    local guidLow = player:GetGUIDLow()
    forceFaction[guidLow] = (arg == "horde" or arg == "alliance") and arg or nil
    DbEnsureRow(guidLow)
    DbSetPrologueDone(guidLow, false)
    Cleanup(player)
    player:SendBroadcastMessage("|cff88ff88[GM]|r Пролог перезапущен.")
    StartPrologue(player)
    return false
end

-- Для сброса прогресса (system/progress_reset.lua): пролог заново, сторона — по фракции персонажа
Chronicles.RestartPrologue = function(player)
    local guidLow = player:GetGUIDLow()
    forceFaction[guidLow] = nil
    DbEnsureRow(guidLow)
    DbSetPrologueDone(guidLow, false)
    Cleanup(player)
    StartPrologue(player)
end

RegisterPlayerEvent(EV_FIRST_LOGIN, OnFirstLogin)
RegisterPlayerEvent(EV_LOGIN, OnLogin)
RegisterPlayerEvent(EV_LOGOUT, OnLogout)
RegisterPlayerEvent(EV_MAP_CHANGE, OnMapChange)
RegisterPlayerEvent(EV_COMMAND, OnCommand)

print("[Chronicles] prologue.lua loaded")
