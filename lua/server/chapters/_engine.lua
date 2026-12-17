--[[
  Хроники Азерота — движок глав «когда → сделать».

  Глава — Lua-описание (lua/server/chapters/ch*.lua) с этапами-функциями. Этап вызывает действия
  (реплики, волны, ожидание области, таймеры) и подписывается на события («игрок вошёл в точку»,
  «волна уничтожена», «у NPC осталось N% здоровья»). Всё, что зависит от места, задаётся в игре:
    • сцена главы (.scene new <id главы>) — постоянные NPC с метками (tag) и объекты лагеря;
    • точки главы (.chapter point <имя> [радиус]) — откуда идут волны, где следы, маршрут.
  Так главу можно перестроить в игре без правки кода.

  Каждый инстанс — своя «партия» главы (run). Таймеры висят на невидимом «якоре» в инстансе,
  поэтому всё выполняется в потоке карты. После reload ale идущие главы сбрасываются.

  GM-команды: .chapter help
]]
Chronicles = Chronicles or {}
local Ch = Chronicles.Chapters or {}
Chronicles.Chapters = Ch
Ch.defs = Ch.defs or {}
Ch.runs = {}

local C = {
    TICK_MS      = 500,     -- шаг движка
    ANCHOR       = 9100239, -- невидимый «якорь» главы (07/10 SQL)
    AGGRO_RANGE  = 30,      -- враги нападают на игроков/союзников в этом радиусе
    ALLY_RANGE   = 40,      -- союзники вступают в бой с врагами в этом радиусе
    ALLY_ASSIST  = 150,     -- и бегут на помощь игроку, если враг рядом с ним, а сами не дальше этого
    ARRIVE_SPREAD = 4,    -- строй союзников у точки прибытия arrive не шире этого (м)
    ARRIVE_AHEAD = 3,     -- на сколько впереди игрока (по взгляду точки arrive) встаёт строй
    LEFTOVER_RANGE = 400, -- при запуске главы убрать в этом радиусе временных NPC главы от прошлых запусков
    ALLY_LEASH = 80,      -- союзник дальше этого от своего места бросает погоню и возвращается (allyLeash главы)
    ENEMY_FACTION = { horde = 11, alliance = 29 }, -- волны в главе Орды — сторона Штормграда, в главе Альянса — Оргриммара
    ALLY_POST    = true,    -- в начале этапа с точкой cp_<этап> бойцы-союзники идут к ней и держатся там
    MARCH_EVERY  = 4,       -- раз в столько секунд волна без цели снова идёт к точке (сек)
    STALL_SEC    = 30,      -- если волна столько секунд ни с кем не дерётся — идёт на ближайшего игрока где угодно
    FULL_GROUP   = 3,       -- при стольких игроках волна в полном составе; меньше — врагов меньше
    AREA_RADIUS  = 6,       -- радиус точки по умолчанию
    RESPAWN_SEC  = 6,       -- через сколько погибший игрок встаёт у контрольной точки
    YELL_RANGE   = 400,     -- «крик» — облачко для всех в инстансе
    -- Маяки на целях «дойти до точки»: светящийся огонёк над точкой, гаснет, когда цель выполнена.
    -- Вид меняется в игре: .chapter beacon <заклинание> (аура-сияние), .chapter beacon model <модель>
    -- (сохраняется в chapters/points/_beacon.cfg). Карты Чёрных топей в клиенте 3.3.5a нет — метки на M невозможны.
    EXIT_PORTAL  = 9100032, -- портал назад в Шаттрат у начала главы (0 — не ставить); точка exit главы, иначе за спиной у начала
    EXIT_DIST    = 6,
    BEACON       = true,
    BEACON_DISPLAY = 10045, -- огонёк (как душа в прологе)
    BEACON_SCALE = 1.5,
    BEACON_SPELL = 0,       -- аура-сияние на маяке (0 — без ауры)
    BEACON_HEIGHT = 2.5,    -- насколько выше земли висит
}
Ch.CFG = C

local TICKS_PER_SEC = 1000 / C.TICK_MS
local SUMMON_MANUAL = 8
local REACT_PASSIVE, REACT_AGGRESSIVE = 0, 2
local TEAM_HORDE = 1

local src = debug.getinfo(1, "S").source:gsub("^@", "")
Ch.DIR = (src:match("^(.*)/[^/]+$") or "lua_scripts/chronicles/chapters") .. "/points"

------------------------------------------------------------------------
-- Точки главы (файл points/<id>.points: return { name = {x,y,z,o,r}, ... })
------------------------------------------------------------------------
local function PointsPath(id) return Ch.DIR .. "/" .. id .. ".points" end

-- Точки главы: из файла points, а недостающие — из координат по умолчанию в описании главы (pointDefaults)
function Ch.LoadPoints(id)
    local t = {}
    local chunk = loadfile(PointsPath(id))
    if chunk then
        local ok, r = pcall(chunk)
        if ok and type(r) == "table" then t = r end
    end
    local def = Ch.defs and Ch.defs[id]
    for n, p in pairs(def and def.pointDefaults or {}) do
        if not t[n] then t[n] = p end
    end
    return t
end

function Ch.SavePoints(id, pts)
    os.execute('mkdir -p "' .. Ch.DIR .. '"')
    local names = {}
    for n in pairs(pts) do names[#names + 1] = n end
    table.sort(names)
    local lines = { "return {" }
    for _, n in ipairs(names) do
        local p = pts[n]
        lines[#lines + 1] = string.format('    ["%s"] = { x = %.3f, y = %.3f, z = %.3f, o = %.3f, r = %.1f },',
            n, p.x, p.y, p.z, p.o or 0, p.r or C.AREA_RADIUS)
    end
    lines[#lines + 1] = "}"
    local f, err = io.open(PointsPath(id), "w")
    if not f then return false, err end
    f:write(table.concat(lines, "\n"), "\n")
    f:close()
    return true
end

------------------------------------------------------------------------
-- Описание глав
------------------------------------------------------------------------
function Ch.Register(def)
    def.stages = def.stages or {}
    def.allies = def.allies or {}
    Ch.defs[def.id] = def
end

-- Глава для игрока: по фракции, среди глав этой карты
------------------------------------------------------------------------
-- Тест за другую фракцию (только GM): .chapter as horde|alliance|off
-- Персонажу на время ставится сторона игрока нужной фракции: свои NPC не нападают, враги главы бьют.
-- Сторона держится до выхода из игры; после переноса на другую карту ставится заново.
------------------------------------------------------------------------
Ch.testTeam = Ch.testTeam or {} -- [guidLow] = "horde" | "alliance"
local TEAM_FACTION = { horde = 2, alliance = 1 } -- шаблоны сторон игрока-орка и игрока-человека
local RACE_FACTION = { [1] = 1, [2] = 2, [3] = 3, [4] = 4, [5] = 5, [6] = 6, [7] = 115, [8] = 116, [10] = 1610, [11] = 1629 }

function Ch.TeamOf(player)
    return Ch.testTeam[player:GetGUIDLow()] or ((player:GetTeam() == TEAM_HORDE) and "horde" or "alliance")
end

-- Почему одной смены стороны мало: к NPC Штормграда (11) и Оргриммара (29) отношение считается
-- по репутации персонажа, а у орка Штормград — «Ненависть» (имя красное, нет диалога и заданий).
-- Поэтому в тесте: 1) персонажу ставится флаг «не учитывать репутацию» (UNIT_FLAG2_IGNORE_REPUTATION);
-- 2) NPC главы получают стороны без репутации (см. TEST_FACTION), так имена и в клиенте не красные.
local UNIT_FIELD_FLAGS_2, FLAG2_IGNORE_REP = 0x6 + 0x36, 0x4
local TEST_FACTION = { [11] = 1, [12] = 1, [84] = 1, [29] = 2, [85] = 2, [83] = 2 } -- столица → «игрок-человек»/«игрок-орк»

function Ch.SetTestTeam(player, team)
    local real = (player:GetTeam() == TEAM_HORDE) and "horde" or "alliance"
    if team == real then team = nil end
    Ch.testTeam[player:GetGUIDLow()] = team
    player:SetFaction(team and TEAM_FACTION[team] or (RACE_FACTION[player:GetRace()] or TEAM_FACTION[real]))
    if team then player:SetFlag(UNIT_FIELD_FLAGS_2, FLAG2_IGNORE_REP) else player:RemoveFlag(UNIT_FIELD_FLAGS_2, FLAG2_IGNORE_REP) end
    return team
end

-- Сторона NPC в главе: если главу запустил GM в тесте за другую фракцию — без репутации
function Ch.NpcFaction(run, f)
    if run and run.testSwap and f then return TEST_FACTION[f] or f end
    return f
end

-- Пройдена ли глава: задание главы сдано
function Ch.Done(player, d)
    return d.quest and player:GetQuestRewardStatus(d.quest) or false
end

-- Главы стороны по порядку: order, затем level, затем id
function Ch.Ordered(team)
    local list = {}
    for _, d in pairs(Ch.defs) do
        if (not team or d.team == team) and not d.disabled then list[#list + 1] = d end
    end
    table.sort(list, function(a, b)
        local ka, kb = a.order or a.level or 0, b.order or b.level or 0
        if ka ~= kb then return ka < kb end
        return a.id < b.id
    end)
    return list
end

-- Глава для игрока: первая непройденная по порядку; все пройдены — последняя (переиграть)
function Ch.DefFor(player, map)
    local last
    for _, d in ipairs(Ch.Ordered(Ch.TeamOf(player))) do
        if not map or d.map == map then
            if not Ch.Done(player, d) then return d end
            last = d
        end
    end
    return last
end

-- Где появляется группа: точка arrive, иначе якорь сцены главы, иначе точка start, иначе nil
function Ch.StartPos(def)
    local arrive = Ch.LoadPoints(def.id).arrive -- точка прибытия (после портала А'дала), если задана
    if arrive then return arrive end
    local S = Chronicles.Scenes
    if S and S.Exists(def.scene) then
        local data = S.Load(def.scene)
        if data and data.anchor then return data.anchor end
    end
    local p = Ch.LoadPoints(def.id).start
    if p then return p end
end

------------------------------------------------------------------------
-- Партия главы (run)
------------------------------------------------------------------------
local Run = {}
Run.__index = Run

local function Dist2(a, x, y)
    local dx, dy = a:GetX() - x, a:GetY() - y
    return math.sqrt(dx * dx + dy * dy)
end

function Run:Map() return (self.anchorObj and self.anchorObj:GetMap()) or self.mapObj end
function Run:Get(guid) local m = self:Map(); return guid and m and m:GetWorldObject(guid) end
function Run:C(guid) local o = self:Get(guid); return o and o:ToCreature() end

function Run:Players(aliveOnly)
    local m = self:Map()
    local out = {}
    for _, p in ipairs(m and m:GetPlayers() or {}) do
        if not aliveOnly or p:IsAlive() then out[#out + 1] = p end
    end
    return out
end

function Run:Point(name)
    local p = self.points[name]
    if not p then
        self:Warn("нет точки «" .. name .. "» (.chapter point " .. name .. ")")
    end
    return p
end

function Run:Warn(text)
    print("[Chronicles] глава " .. self.def.id .. ": " .. text)
    for _, p in ipairs(self:Players()) do
        if p:GetGMRank() > 0 then p:SendBroadcastMessage("|cffff8800[Глава]|r " .. text) end
    end
end

-- NPC по метке сцены или созданные главой с меткой
function Run:Npcs(tag)
    local out = {}
    for _, g in ipairs(self.tags[tag] or {}) do
        local c = self:C(g)
        if c then out[#out + 1] = c end
    end
    return out
end
function Run:Npc(tag) return self:Npcs(tag)[1] end

function Run:Tag(tag, c)
    self.tags[tag] = self.tags[tag] or {}
    table.insert(self.tags[tag], c:GetGUID())
end

-- who: существо, метка NPC (сцена или Spawn с tag) или имя волны (первый живой из неё)
local function Who(run, who)
    if type(who) ~= "string" then return who end
    local c = run:Npc(who)
    if c then return c end
    for _, g in ipairs((run.waveUnits or {})[who] or {}) do
        local u = run:C(g)
        if u and u:IsAlive() then return u end
    end
end
Run.Who = Who

-- Реплика облачком. who — метка или существо
function Run:Say(who, text)
    local c = Who(self, who)
    if not c then return self:Warn("некому сказать: " .. tostring(who)) end
    local S = Chronicles.Scenes
    if S and S.SayBubble then S.SayBubble(c, text) else c:SendUnitSay(text, 0) end
end

-- «Крик»: та же речь, но слышат все в инстансе
function Run:Yell(who, text)
    local S = Chronicles.Scenes
    local old = S and S.BUBBLE_RANGE
    if S then S.BUBBLE_RANGE = C.YELL_RANGE end
    self:Say(who, text)
    if S then S.BUBBLE_RANGE = old end
end

-- Цепочка реплик: { {"delane", "..."}, {"delane", "...", 4}, ... } — третье число: пауза перед репликой, сек
function Run:Lines(list, done)
    local t = 0
    for _, l in ipairs(list) do
        t = t + (l[3] or 4)
        self:After(t, function(r) r:Say(l[1], l[2]) end)
    end
    if done then self:After(t + 2, done) end
end

-- Таймер (сек) в рамках этапа: при перезапуске этапа сбрасывается
function Run:After(sec, fn)
    table.insert(self.timers, { at = self.tick + math.max(1, math.floor(sec * TICKS_PER_SEC)), fn = fn, stage = self.stageGen })
end

-- Настройки маяка из файла (меняются командой .chapter beacon)
local function BeaconCfgPath() return Ch.DIR .. "/_beacon.cfg" end
local function BeaconCfg()
    local chunk = loadfile(BeaconCfgPath())
    local ok, t = chunk and pcall(chunk)
    t = (ok and type(t) == "table") and t or {}
    return { spell = t.spell or C.BEACON_SPELL, display = t.display or C.BEACON_DISPLAY, scale = t.scale or C.BEACON_SCALE }
end
Ch.BeaconCfg = BeaconCfg

local function DressBeacon(c, cfg)
    c:SetDisplayId(cfg.display)
    c:SetScale(cfg.scale)
    c:SetReactState(REACT_PASSIVE)
    if cfg.spell and cfg.spell > 0 then c:AddAura(cfg.spell, c) end
end

function Run:Beacon(p)
    if not C.BEACON or not self.anchorObj then return nil end
    local z = Ch.Ground(self:Map(), p.x, p.y, p.z) + C.BEACON_HEIGHT
    local c = self.anchorObj:SpawnCreature(C.ANCHOR, p.x, p.y, z, 0, SUMMON_MANUAL)
    if not c then return nil end
    c:SetDisableGravity(true)
    DressBeacon(c, BeaconCfg())
    table.insert(self.spawned, c:GetGUID())
    self.beacons = self.beacons or {}
    self.beacons[c:GetGUID()] = true
    return c:GetGUID()
end

function Run:Unbeacon(guid)
    if not guid then return end
    local c = self:C(guid)
    if c then c:DespawnOrUnsummon(0) end
    if self.beacons then self.beacons[guid] = nil end
end

-- Ждать, пока живой игрок войдёт в точку (над точкой — маяк)
function Run:OnArea(name, fn, opts)
    local p = self:Point(name)
    if not p then return end
    local beacon = not (opts and opts.beacon == false) and self:Beacon(p) or nil
    table.insert(self.waits, { kind = "area", p = p, fn = fn, stage = self.stageGen, beacon = beacon })
end

-- Ждать, пока союзник (метка) дойдёт до своего места; timeout сек — сработать в любом случае
function Run:OnHome(who, fn, timeout)
    table.insert(self.waits, { kind = "home", who = who, fn = fn, stage = self.stageGen,
        till = timeout and (self.tick + timeout * TICKS_PER_SEC) or nil })
end

-- Ждать, пока здоровье существа опустится до pct %
function Run:OnHealth(c, pct, fn)
    if not c then return end
    table.insert(self.waits, { kind = "hp", guid = c:GetGUID(), pct = pct, fn = fn, stage = self.stageGen })
end

-- То же по метке NPC или имени волны (story: существо может появиться после регистрации)
function Run:OnHealthOf(who, pct, fn)
    table.insert(self.waits, { kind = "hp_who", who = who, pct = pct, fn = fn, stage = self.stageGen })
end

-- Создать существо у точки (или по координатам {x,y,z,o})
-- Высота земли рядом с z (если карта знает её и она близко), иначе z как есть
local function Ground(map, x, y, z)
    local h = map and map:GetHeight(x, y)
    if h and math.abs(h - z) <= 8 then return h + 0.1 end
    return z
end
Ch.Ground = Ground

local function Around(run, p, spread, i, n)
    local x, y = p.x, p.y
    if spread and spread > 0 and n > 1 then
        local a = (i / n) * 2 * math.pi + math.random() * 0.5
        local d = spread * (0.5 + math.random() * 0.5)
        x, y = p.x + math.cos(a) * d, p.y + math.sin(a) * d
    end
    return x, y, Ground(run:Map(), x, y, p.z)
end

-- Копия сцены, где NPC и объекты стоят на земле (черновые расстановки могут быть чуть выше/ниже)
local function Grounded(data, map)
    local out = { id = data.id, map = data.map, anchor = data.anchor, npcs = {}, objects = {} }
    for _, list in ipairs({ "npcs", "objects" }) do
        for _, e in ipairs(data[list] or {}) do
            local c = {}
            for k, v in pairs(e) do c[k] = v end
            c.z = Ground(map, c.x, c.y, c.z)
            table.insert(out[list], c)
        end
    end
    return out
end

function Run:Spawn(entry, where, opts)
    opts = opts or {}
    local p = type(where) == "string" and self:Point(where) or where
    if not p then return {} end
    local out = {}
    local n = opts.count or 1
    for i = 1, n do
        local x, y, z = Around(self, p, opts.spread or (n > 1 and 4 or 0), i, n)
        local c = self.anchorObj:SpawnCreature(entry, x, y, z, opts.o or p.o or 0, SUMMON_MANUAL)
        if c then
            if opts.passive then c:SetReactState(REACT_PASSIVE); c:SetFaction(35) end
            if opts.faction then c:SetFaction(opts.faction) end
            if self.testSwap then c:SetFaction(Ch.NpcFaction(self, c:GetFaction())) end
            if opts.tag then self:Tag(opts.tag, c) end
            table.insert(self.spawned, c:GetGUID())
            out[#out + 1] = c
        else
            self:Warn("не создано существо " .. entry)
        end
    end
    return out
end

-- Волна врагов: spec = { {entry, count, abilities = {...}}, ..., march = "точка" | true }. onClear — когда все погибли.
-- march: волна сама идёт к этой точке (true — к текущей контрольной точке этапа) и нападает на тех,
--   кто в радиусе AGGRO_RANGE. Без march враги ждут на месте (засада).
-- Число врагов уменьшается, если игроков меньше FULL_GROUP.
-- abilities: { {spell = id, every = сек, target = "victim"|"self"} }
function Run:Wave(name, spec, where, onClear)
    local g = { name = name, guids = {}, onClear = onClear, stage = self.stageGen,
                march = spec.march, lastFight = self.tick }
    local np = math.max(1, #self:Players())
    for _, s in ipairs(spec) do
        local n = s[2] or 1
        -- меньше игроков — меньше врагов (одиночные противники, например боссы, не уменьшаются)
        if n > 1 and np < C.FULL_GROUP then n = math.max(1, math.ceil(n * (np + 1) / (C.FULL_GROUP + 1))) end
        -- Сторона врагов: столица противника. Она точно враждебна и игрокам главы, и союзникам-NPC
        -- (у «монстров» 14 вражда с NPC городов не гарантирована — союзники их не атаковали)
        local fac = s.faction or self.def.enemyFaction or (self.def.team == "horde" and C.ENEMY_FACTION.horde or C.ENEMY_FACTION.alliance)
        for _, c in ipairs(self:Spawn(s[1], where, { count = n, spread = 5, faction = fac })) do
            table.insert(g.guids, c:GetGUID())
            self.enemies[c:GetGUIDLow()] = { guid = c:GetGUID(), abilities = s.abilities, next = {} }
        end
    end
    self.groups[name] = g
    self.waveUnits = self.waveUnits or {}
    self.waveUnits[name] = g.guids
    return g
end

function Run:Kill(who)
    local c = Who(self, who)
    if c and c:IsAlive() then self.mortal[c:GetGUIDLow()] = true; c:Kill(c, false) end
end

function Run:Despawn(guids)
    for _, g in ipairs(guids or {}) do
        local c = self:C(g)
        if c then c:DespawnOrUnsummon(0) end
    end
end

-- Дополнительная сцена (например, лагерь появляется по ходу главы)
function Run:SpawnScene(id)
    local S = Chronicles.Scenes
    if not (S and S.Exists(id)) then return self:Warn("нет сцены " .. id .. " (.scene new " .. id .. ")") end
    local data = Grounded(S.Load(id), self:Map())
    local res = S.Spawn(self.anchorObj, data, nil, function(c, e) self:SetupNpc(c, e) end)
    for _, g in ipairs(res.guids) do table.insert(self.sceneGuids, g) end
end

-- Союзники и роли NPC сцены (метки из def.allies)
function Run:SetupNpc(c, e)
    if e and e.tag then self:Tag(e.tag, c) end
    local role = e and e.tag and (self.def.allies or {})[e.tag]
    if not role then
        if self.testSwap then c:SetFaction(Ch.NpcFaction(self, c:GetFaction())) end
        return
    end
    if role.faction then c:SetFaction(role.faction) end
    if self.testSwap then c:SetFaction(Ch.NpcFaction(self, c:GetFaction())) end
    if role.npcflag then c:SetNPCFlags(role.npcflag) end
    if role.fight then
        self.allies[c:GetGUIDLow()] = c:GetGUID()
        if e.act and e.act ~= "stand" then
            -- у NPC своё поведение из сцены (патруль, блуждание…): глава не держит его на месте
            self.roamers = self.roamers or {}
            self.roamers[c:GetGUIDLow()] = true
        else
            self.allyHome = self.allyHome or {}
            self.allyHome[c:GetGUIDLow()] = { x = c:GetX(), y = c:GetY(), z = c:GetZ(), o = c:GetO() }
        end
    end
    if role.protect then self.protected[c:GetGUIDLow()] = true end
end

-- Переход к этапу: контрольная точка для перерождения и перезапуска
function Run:Stage(name)
    local fn = self.def.stages[name]
    if not fn then return self:Warn("нет этапа " .. name) end
    self.stage = name
    self.stageGen = self.stageGen + 1
    self.counters = {}
    self.checkpoint = self.points["cp_" .. name] or self.checkpoint
    local post = self.points["cp_" .. name]
    if C.ALLY_POST and post then
        -- бойцы-союзники встают вокруг контрольной точки этапа; после боя возвращаются туда же
        local i, n = 0, 0
        for _ in pairs(self.allies) do n = n + 1 end
        for _, g in pairs(self.allies) do
            local a = self:C(g)
            if a and a:IsAlive() and not (self.roamers or {})[a:GetGUIDLow()] then
                i = i + 1
                local ang = (i / math.max(1, n)) * 2 * math.pi
                local x, y = post.x + math.cos(ang) * 4, post.y + math.sin(ang) * 4
                local z = Ground(self:Map(), x, y, post.z)
                a:SetHomePosition(x, y, z, ang + math.pi)
                self.allyHome = self.allyHome or {}
                self.allyHome[a:GetGUIDLow()] = { x = x, y = y, z = z, o = ang + math.pi }
                if not a:IsInCombat() then a:MoveTo(1, x, y, z, true) end
            end
        end
    end
    print("[Chronicles] глава " .. self.def.id .. " (" .. self.instance .. "): этап " .. name)
    local ok, err = pcall(fn, self)
    if not ok then self:Warn("ошибка этапа " .. name .. ": " .. tostring(err)) end
end

-- Перезапуск текущего этапа (вся группа погибла)
function Run:Restart()
    for _, g in pairs(self.groups) do self:Despawn(g.guids) end
    for _, w in ipairs(self.waits) do self:Unbeacon(w.beacon) end
    self.groups, self.enemies, self.waveUnits, self.counters = {}, {}, {}, {}
    self.waits, self.timers = {}, {}
    if self.def.onRestart then pcall(self.def.onRestart, self, self.stage) end
    self:Stage(self.stage)
end

-- Задание главы засчитано всем; награду выдаёт сдача задания (см. chapters/ch1.lua)
function Run:Finish()
    self.finished = true
    local q = self.def.quest
    for _, p in ipairs(self:Players()) do
        if q then
            if p:GetQuestStatus(q) == 0 and not p:GetQuestRewardStatus(q) then p:AddQuest(q) end
            if p:GetQuestStatus(q) == 3 then p:CompleteQuest(q) end
        end
    end
end

------------------------------------------------------------------------
-- Шаг движка
------------------------------------------------------------------------
local function Nearest(c, list, range)
    local best, bd
    for _, u in ipairs(list) do
        if u:IsAlive() then
            local d = c:GetDistance(u)
            if d <= range and (not bd or d < bd) then best, bd = u, d end
        end
    end
    return best
end

function Run:Step()
    self.tick = self.tick + 1
    local players = self:Players(true)
    -- кого враги могут атаковать: живые игроки не в режиме GM (.gm on — враги стоят, если цель только GM)
    local targets = {}
    for _, p in ipairs(players) do if not p:IsGM() then targets[#targets + 1] = p end end

    -- таймеры
    local due = {}
    for i = #self.timers, 1, -1 do
        local t = self.timers[i]
        if t.stage ~= self.stageGen then table.remove(self.timers, i)
        elseif self.tick >= t.at then table.remove(self.timers, i); due[#due + 1] = t end
    end
    for _, t in ipairs(due) do
        local ok, err = pcall(t.fn, self)
        if not ok then self:Warn("ошибка таймера: " .. tostring(err)) end
    end

    -- ожидания
    for i = #self.waits, 1, -1 do
        local w = self.waits[i]
        local fire = false
        if w.stage ~= self.stageGen then table.remove(self.waits, i); self:Unbeacon(w.beacon)
        elseif w.kind == "area" then
            for _, p in ipairs(players) do
                if Dist2(p, w.p.x, w.p.y) <= (w.p.r or C.AREA_RADIUS) and math.abs(p:GetZ() - w.p.z) < 12 then
                    fire = p; break
                end
            end
        elseif w.kind == "home" then
            local c = Who(self, w.who)
            local home = c and (self.allyHome or {})[c:GetGUIDLow()]
            if c and home and Dist2(c, home.x, home.y) <= 4 then fire = c
            elseif w.till and self.tick >= w.till then fire = c or true end
        elseif w.kind == "hp" then
            local c = self:C(w.guid)
            if c and c:IsAlive() and c:GetHealthPct() <= w.pct then fire = c end
        elseif w.kind == "hp_who" then -- по метке или имени волны: существо может появиться позже
            local c = Who(self, w.who)
            if c and c:IsAlive() and c:GetHealthPct() <= w.pct then fire = c end
        end
        if fire and self.waits[i] == w then
            table.remove(self.waits, i)
            self:Unbeacon(w.beacon)
            local ok, err = pcall(w.fn, self, fire)
            if not ok then self:Warn("ошибка события: " .. tostring(err)) end
        end
    end

    -- волны: бой и зачистка
    local allyUnits = {}
    for _, g in pairs(self.allies) do local c = self:C(g); if c and c:IsAlive() then allyUnits[#allyUnits + 1] = c end end
    local enemyUnits = {}
    for name, g in pairs(self.groups) do
        local alive = 0
        for _, guid in ipairs(g.guids) do
            local c = self:C(guid)
            if c and c:IsAlive() then
                alive = alive + 1
                enemyUnits[#enemyUnits + 1] = c
                if not c:IsInCombat() then
                    local target = Nearest(c, targets, C.AGGRO_RANGE) or Nearest(c, allyUnits, C.AGGRO_RANGE)
                    if not target and g.march and self.tick - g.lastFight >= C.STALL_SEC * TICKS_PER_SEC then
                        target = Nearest(c, targets, 100000) -- волна застоялась: идёт на игрока, где бы он ни был
                    end
                    if target then
                        c:AttackStart(target)
                    elseif g.march then
                        local e = self.enemies[c:GetGUIDLow()]
                        local dest = (g.march == true) and self.checkpoint or self.points[g.march]
                        if not dest then -- нет контрольной точки этапа: идти к ближайшему игроку
                            local pl = Nearest(c, players, 100000)
                            if pl then dest = { x = pl:GetX(), y = pl:GetY(), z = pl:GetZ() } end
                        end
                        if e and dest and (not e.marchAt or self.tick >= e.marchAt) then
                            e.marchAt = self.tick + C.MARCH_EVERY * TICKS_PER_SEC
                            c:MoveTo(1, dest.x, dest.y, dest.z, true)
                        end
                    end
                else
                    g.lastFight = self.tick
                    local e = self.enemies[c:GetGUIDLow()]
                    for i, a in ipairs(e and e.abilities or {}) do
                        if not e.next[i] then e.next[i] = self.tick + math.floor((a.first or a.every) * TICKS_PER_SEC) end
                        if self.tick >= e.next[i] then
                            local target = (a.target == "self") and c or c:GetVictim()
                            if target then c:CastSpell(target, a.spell, a.triggered ~= false) end
                            e.next[i] = self.tick + math.floor(a.every * TICKS_PER_SEC)
                        end
                    end
                end
            end
        end
        if alive == 0 and not g.cleared then
            g.cleared = true
            self.groups[name] = nil
            if g.onClear and g.stage == self.stageGen then
                local ok, err = pcall(g.onClear, self)
                if not ok then self:Warn("ошибка после волны: " .. tostring(err)) end
            end
        end
    end
    local leash = self.def.allyLeash or C.ALLY_LEASH
    for _, a in ipairs(allyUnits) do
        local home = (self.allyHome or {})[a:GetGUIDLow()]
        local away = home and Dist2(a, home.x, home.y) or 0
        if a:IsInCombat() and home and away > leash then
            -- убежал слишком далеко за врагом: бросает бой и возвращается на место
            a:ClearInCombat()
            a:MoveTo(2, home.x, home.y, home.z, true)
        elseif not a:IsInCombat() and home and away > 3 and not Nearest(a, enemyUnits, C.ALLY_RANGE) then
            -- после боя — на место (раз в несколько секунд, пока не дойдёт)
            local low = a:GetGUIDLow()
            self.allyBack = self.allyBack or {}
            if (self.allyBack[low] or 0) <= self.tick then
                self.allyBack[low] = self.tick + 3 * TICKS_PER_SEC
                a:MoveTo(2, home.x, home.y, home.z, true)
            end
        end
        if not a:IsInCombat() then
            local t = Nearest(a, enemyUnits, C.ALLY_RANGE)
            if t and home and Dist2(t, home.x, home.y) > leash then t = nil end -- за пределами поводка не гонится
            if not t then
                -- помощь игрокам: враг рядом с кем-то из игроков, а союзник не дальше ALLY_ASSIST — бежит на помощь
                for _, e in ipairs(enemyUnits) do
                    if a:GetDistance(e) <= C.ALLY_ASSIST and Nearest(e, players, C.ALLY_RANGE)
                        and (not home or Dist2(e, home.x, home.y) <= leash) then
                        if not t or a:GetDistance(e) < a:GetDistance(t) then t = e end
                    end
                end
            end
            if t then a:AttackStart(t) end
        end
    end

    -- гибель группы
    local all = self:Players()
    if #all > 0 and #players == 0 and not self.wiped then
        self.wiped = self.tick
    elseif self.wiped and #players > 0 then
        self.wiped = nil
    end
    if self.wiped and self.tick - self.wiped >= 3 * TICKS_PER_SEC then
        self.wiped = nil
        self:Warn("группа погибла — этап «" .. tostring(self.stage) .. "» начинается заново")
        for _, p in ipairs(all) do Ch.Revive(p, self) end
        self:Restart()
    end

    -- инстанс опустел: убрать через 10 минут
    if #all == 0 then
        self.emptyTicks = (self.emptyTicks or 0) + 1
        if self.emptyTicks > 600 * TICKS_PER_SEC then Ch.Stop(self) end
    else
        self.emptyTicks = 0
    end
end

------------------------------------------------------------------------
-- Запуск, перерождение, остановка
------------------------------------------------------------------------
-- Глава в инстансе объекта. Заодно обновляет ссылку на якорь: в ALE объект действителен только внутри
-- того события, где он получен, а команды и события игрока приходят вне таймера якоря.
function Ch.RunOf(obj)
    local run = obj and Ch.runs[obj:GetMapId() .. ":" .. obj:GetInstanceId()]
    if run then
        local m = obj:GetMap()
        run.mapObj = m
        local a = m and m:GetWorldObject(run.anchorGuid)
        run.anchorObj = a or nil
    end
    return run
end

function Ch.Start(player, def)
    local key = player:GetMapId() .. ":" .. player:GetInstanceId()
    if Ch.runs[key] then return Ch.runs[key] end
    local anchor = player:SpawnCreature(C.ANCHOR, player:GetX(), player:GetY(), player:GetZ() - 2, 0, SUMMON_MANUAL)
    if not anchor then
        player:SendBroadcastMessage("|cffff8800[Глава]|r не создан якорь главы " .. C.ANCHOR .. " — примени SQL 10_chapter1.sql")
        return nil
    end
    anchor:SetReactState(REACT_PASSIVE)
    local run = setmetatable({
        def = def, instance = player:GetInstanceId(), key = key,
        anchorObj = anchor, anchorGuid = anchor:GetGUID(),
        points = Ch.LoadPoints(def.id),
        tick = 0, stageGen = 0, timers = {}, waits = {}, groups = {}, enemies = {},
        allies = {}, protected = {}, mortal = {}, tags = {}, spawned = {}, sceneGuids = {},
    }, Run)
    Ch.runs[key] = run
    run.testSwap = Ch.testTeam[player:GetGUIDLow()] ~= nil -- GM тестирует чужую фракцию
    run.checkpoint = run.points.cp_start or Ch.StartPos(def)

    -- Таймер на якоре: выполняется в потоке карты
    anchor:RegisterEvent(function(_, _, _, a)
        local r = Ch.runs[key]
        if not r or not a then return end
        r.anchorObj = a
        r.mapObj = a:GetMap()
        local ok, err = pcall(Run.Step, r)
        if not ok then
            -- ошибка шага: в консоль всегда, GM в игре — один раз на каждую новую ошибку (иначе глава «молча» стоит)
            print("[Chronicles] глава " .. r.def.id .. ": " .. tostring(err))
            if r.lastError ~= tostring(err) then
                r.lastError = tostring(err)
                r:Warn("|cffff4040ошибка шага главы:|r " .. tostring(err))
            end
        end
    end, C.TICK_MS, 0)

    -- Остатки прошлых запусков (после reload ale или сбоя Lua забыл о главе, а NPC остались): убрать
    -- временных NPC тех же номеров рядом, чтобы герои не двоились
    local S = Chronicles.Scenes
    do
        local entries = {}
        for _, t in ipairs(def.npcs or {}) do entries[tonumber(t.entry) or 0] = true end
        for _, en in ipairs(def.enemyEntries or {}) do entries[en] = true end
        local sids = { def.scene }
        for _, sid in ipairs(def.extraScenes or {}) do sids[#sids + 1] = sid end
        for _, sid in ipairs(sids) do
            local data = S and S.Exists(sid) and S.Load(sid)
            for _, e in ipairs(data and data.npcs or {}) do entries[e.entry] = true end
        end
        local n = 0
        for _, c in ipairs(anchor:GetCreaturesInRange(C.LEFTOVER_RANGE) or {}) do
            if entries[c:GetEntry()] and c:GetDBTableGUIDLow() == 0 then c:DespawnOrUnsummon(0); n = n + 1 end
        end
        if n > 0 then print("[Chronicles] глава " .. def.id .. ": убраны остатки прошлого запуска, NPC " .. n) end
    end

    -- Сцена главы: союзники, декорации
    if S and S.Exists(def.scene) then
        local data = Grounded(S.Load(def.scene), anchor:GetMap())
        local arrive = run.points.arrive
        local homes = {}
        if arrive then
            -- союзники появляются плотным строем у точки прибытия (чуть впереди игрока) и бегут на свои места в сцене.
            -- Строй считается от центра самих союзников (не от якоря сцены) и ужат до ARRIVE_SPREAD м
            local list, cx, cy = {}, 0, 0
            for _, e in ipairs(data.npcs) do
                if e.tag and def.allies[e.tag] then list[#list + 1] = e; cx = cx + e.x; cy = cy + e.y end
            end
            if #list > 0 then
                cx, cy = cx / #list, cy / #list
                local far = 0
                for _, e in ipairs(list) do far = math.max(far, Dist2({ GetX = function() return e.x end, GetY = function() return e.y end }, cx, cy)) end
                local k = far > C.ARRIVE_SPREAD and C.ARRIVE_SPREAD / far or 1
                local o = arrive.o or 0
                local fx, fy = arrive.x + math.cos(o) * C.ARRIVE_AHEAD, arrive.y + math.sin(o) * C.ARRIVE_AHEAD
                for _, e in ipairs(list) do
                    homes[e] = { x = e.x, y = e.y, z = e.z, o = e.o }
                    e.x = fx + (e.x - cx) * k
                    e.y = fy + (e.y - cy) * k
                    e.z = Ground(anchor:GetMap(), e.x, e.y, arrive.z)
                    e.o = o
                end
                run:Warn(string.format("прибытие: %d союзников у arrive (%.1f, %.1f), бегут к сцене (%.1f, %.1f)", #list, fx, fy, cx, cy))
            end
        end
        local res = S.Spawn(anchor, data, nil, function(c, e)
            run:SetupNpc(c, e)
            local h = homes[e]
            if h then
                if run.allyHome and run.allyHome[c:GetGUIDLow()] then run.allyHome[c:GetGUIDLow()] = h end
                if c.SetWalk then c:SetWalk(false) end
                c:MoveTo(2, h.x, h.y, h.z, true)
            end
        end)
        run.sceneGuids = res.guids
    else
        run:Warn("нет сцены " .. def.scene .. " — союзники не расставлены (.scene new " .. def.scene .. ")")
    end
    -- Выход: портал в Шаттрат у начала главы — уйти можно в любой момент (сдать «Начало начал» А'далу, отдохнуть)
    local sp = run.points.exit or Ch.StartPos(def)
    if C.EXIT_PORTAL > 0 and sp then
        local o = sp.o or 0
        local d = run.points.exit and 0 or C.EXIT_DIST
        local x, y = sp.x - math.cos(o) * d, sp.y - math.sin(o) * d
        local go = anchor:SummonGameObject(C.EXIT_PORTAL, x, y, Ground(anchor:GetMap(), x, y, sp.z), o, 0)
        if go then run.exitGuid = go:GetGUID() end
    end
    run:Stage(def.start or "start")
    return run
end

-- who — любой действительный объект в инстансе (игрок, вызвавший остановку), если якоря уже нет
function Ch.Stop(run, who)
    run:Despawn(run.spawned)
    local exit = run.exitGuid and run:Get(run.exitGuid)
    if exit then exit:Despawn() end
    local S = Chronicles.Scenes
    local owner = run.anchorObj or who
    if S and owner then S.Despawn(owner, run.sceneGuids) end
    local a = run:C(run.anchorGuid)
    if a then a:RemoveEvents(); a:DespawnOrUnsummon(0) end
    Ch.runs[run.key] = nil
end

-- Где стоять GM, чтобы смотреть этап: точка из def.stagePoint, иначе cp_<этап>, иначе начало главы
function Ch.StagePoint(def, pts, stage)
    if stage then
        local p = pts[(def.stagePoint or {})[stage] or ""] or pts["cp_" .. stage]
        if p then return p end
    end
    return Ch.StartPos(def)
end

-- Поднять игрока у контрольной точки этапа
function Ch.Revive(player, run)
    if not player:IsAlive() then player:ResurrectPlayer(70) end
    local p = run.checkpoint
    if p then player:Teleport(run.def.map, p.x, p.y, p.z, p.o or 0) end
end

-- Вход в главу через портал: перенос к началу главы своей фракции
function Ch.Enter(player)
    local def = Ch.DefFor(player)
    if not def then return false end
    local p = Ch.StartPos(def)
    if not p then return false end
    -- пришёл через портал А'дала: глава запускается и у GM (иначе GM попадает в пустую землю)
    Ch.entering = Ch.entering or {}
    Ch.entering[player:GetGUIDLow()] = true
    player:Teleport(def.map, p.x, p.y, p.z, p.o or 0)
    return true
end

------------------------------------------------------------------------
-- События
------------------------------------------------------------------------
local function OnArrive(_, player)
    local def = Ch.DefFor(player, player:GetMapId())
    if not def or player:GetInstanceId() == 0 then return end
    local low = player:GetGUIDLow()
    local viaPortal = Ch.entering and Ch.entering[low]
    if Ch.entering then Ch.entering[low] = nil end
    if player:GetGMRank() > 0 and not viaPortal and not Ch.RunOf(player) then
        -- GM пришёл строить (.tele, .chapter go): глава сама не запускается
        player:SendBroadcastMessage("|cff88ff88[Глава]|r " .. def.id .. ": .chapter start — запустить, .chapter leave — назад в Шаттрат")
        return
    end
    player:RegisterEvent(function(_, _, _, p)
        if not p or p:GetMapId() ~= def.map then return end
        if not Ch.RunOf(p) then Ch.Start(p, def) end
    end, 2500, 1)
end

local function OnDeath(_, _, player)
    local run = Ch.RunOf(player)
    if not run then return end
    player:RegisterEvent(function(_, _, _, p)
        local r = p and Ch.RunOf(p)
        if r and not p:IsAlive() and #r:Players(true) > 0 then Ch.Revive(p, r) end
    end, C.RESPAWN_SEC * 1000, 1)
end

-- Нажал «Отпустить дух»: вернуть в инстанс живым (иначе улетит на кладбище снаружи)
local lastRun = {}
local function OnRepop(_, player)
    local run = Ch.RunOf(player)
    if not run then return end
    lastRun[player:GetGUIDLow()] = run
    player:RegisterEvent(function(_, _, _, p) if p then Ch.Revive(p, run) end end, 500, 1)
end

-- Защищённые союзники не погибают, пока глава сама их не «убьёт»
local function OnDamage(_, c, _, damage)
    local run = Ch.RunOf(c)
    if not run then return end
    local low = c:GetGUIDLow()
    if run.protected[low] and not run.mortal[low] and damage >= c:GetHealth() then
        return false, math.max(0, c:GetHealth() - 1)
    end
    local floor = run.floors and run.floors[low]
    if floor then
        local min = math.floor(c:GetMaxHealth() * floor / 100)
        if c:GetHealth() - damage < min then return false, math.max(0, c:GetHealth() - min) end
    end
end

function Ch.RegisterDamageGuard(entry) RegisterCreatureEvent(entry, 9, OnDamage) end

RegisterPlayerEvent(28, OnArrive)
-- тест за другую фракцию: сторона заново после переноса на другую карту; при выходе — забыть
RegisterPlayerEvent(28, function(_, player)
    local team = player and Ch.testTeam[player:GetGUIDLow()]
    if not team then return end
    -- вне карт глав (Шаттрат, столицы) тест выключается сам: иначе там «чужие» NPC красные
    local onChapterMap = false
    for _, d in pairs(Ch.defs) do if d.map == player:GetMapId() then onChapterMap = true end end
    if onChapterMap then
        player:SetFaction(TEAM_FACTION[team])
        player:SetFlag(UNIT_FIELD_FLAGS_2, FLAG2_IGNORE_REP)
    else
        Ch.SetTestTeam(player, nil)
        player:SendBroadcastMessage("|cff88ff88[Глава]|r Тест за другую фракцию выключен: ты вне глав, снова за свою.")
    end
end)
RegisterPlayerEvent(4, function(_, player) if player then Ch.testTeam[player:GetGUIDLow()] = nil end end)
RegisterPlayerEvent(8, OnDeath)
RegisterPlayerEvent(35, OnRepop)

------------------------------------------------------------------------
-- GM-команды .chapter
------------------------------------------------------------------------
local HELP = [==[
.chapter list                  главы и их точки
.chapter as horde|alliance|off тест за другую фракцию: свои NPC не нападают (go/test включают сами)
.chapter progress [horde|alliance] цепочка глав: что пройдено и куда ведёт портал (на выбранного игрока или на себя)
.chapter reset <глава>         сделать главу снова не пройденной
.chapter complete <глава>      засчитать главу, чтобы открылась следующая
.chapter leave                 назад в Шаттрат к А'далу (с любой карты)
.chapter quest [глава]         задание главы в журнал без проверки расы (для теста за другую фракцию)
.chapter edit <id>             выбрать главу для расстановки точек
.chapter point <имя> [радиус]  точка на твоём месте (перезаписывает)
.chapter delpoint <имя>        удалить точку
.chapter points                точки выбранной главы
.chapter go [id]               перенестись к началу главы (с любой карты)
.chapter test <id> [этап]      с любой карты: к главе, запустить, сразу нужный этап
.chapter goto <имя>            перенестись к точке
.chapter check [id]            чего не хватает главе (точки, сцена)
.chapter start [id]            запустить главу в текущем инстансе
.chapter stage <имя>           перейти к этапу
.chapter stop                  остановить главу в этом инстансе
.chapter status                состояние главы в этом инстансе
.chapter dump [id]             (для билдера) состояние главы строками [SCN]
]==]

local editing = {} -- [guidLow] = id главы

local function Msg(p, t) p:SendBroadcastMessage("|cff88ff88[Глава]|r " .. t) end

local function Check(p, def)
    local pts = Ch.LoadPoints(def.id)
    local miss = {}
    for _, n in ipairs(def.points or {}) do if not pts[n] then miss[#miss + 1] = n end end
    local S = Chronicles.Scenes
    local scene = S and S.Exists(def.scene)
    Msg(p, def.id .. ": сцена " .. def.scene .. (scene and " есть" or " НЕТ") ..
        "; точки: " .. (#miss == 0 and "все на месте" or ("нет " .. table.concat(miss, ", "))))
    if def.tags then Msg(p, "Метки сцены: " .. table.concat(def.tags, ", ")) end
    if def.extraScenes then
        for _, s in ipairs(def.extraScenes) do Msg(p, "Доп. сцена " .. s .. (S and S.Exists(s) and " есть" or " НЕТ")) end
    end
end

local function OnCommand(_, p, command)
    local words = {}
    for w in command:gsub("^%s*%.?", ""):gmatch("%S+") do words[#words + 1] = w end
    if not words[1] or words[1]:lower() ~= "chapter" then return end
    if p:GetGMRank() < 1 then return end
    local sub = (words[2] or "help"):lower()
    local low = p:GetGUIDLow()
    local run = Ch.RunOf(p)
    local cur = editing[low] and Ch.defs[editing[low]]
    -- глава без id: указанная, идущая здесь, выбранная для правки, глава этой карты, глава твоей фракции
    local function Pick(word)
        return Ch.defs[word or ""] or (run and run.def) or cur or Ch.DefFor(p, p:GetMapId()) or Ch.DefFor(p)
    end

    if sub == "dump" then
        -- Для билдера: список глав, точки выбранной главы, NPC для сцены, ход главы
        local function out(t) p:SendBroadcastMessage("[SCN]" .. table.concat(t, "~")) end
        local ids = {}
        for id in pairs(Ch.defs) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local cd = Ch.defs[id]
            local cpts, set = Ch.LoadPoints(id), 0
            for _, n in ipairs(cd.points or {}) do if cpts[n] then set = set + 1 end end
            out({ "chl", id, cd.title or id, cd.team, cd.level or 0, set, #(cd.points or {}), cd.map or "", Ch.Done(p, cd) and 1 or 0 })
        end
        out({ "chlend", #ids })
        local d = Ch.defs[words[3] or ""] or cur
        if not d then out({ "chnone" }) return false end
        editing[low] = d.id
        local S = Chronicles.Scenes
        out({ "chap", d.id, d.title or "", d.team, d.map, d.scene, (S and S.Exists(d.scene)) and 1 or 0,
              run and run.def.id == d.id and tostring(run.stage) or "", p:GetMapId() })
        local pts = Ch.LoadPoints(d.id)
        for _, n in ipairs(d.points or {}) do
            local pt = pts[n]
            local dist = (pt and p:GetMapId() == d.map) and string.format("%.0f", math.sqrt((p:GetX() - pt.x) ^ 2 + (p:GetY() - pt.y) ^ 2)) or ""
            out({ "cpt", n, pt and 1 or 0, (d.pointDesc or {})[n] or "", dist, pt and string.format("%.0f", pt.r or C.AREA_RADIUS) or "" })
        end
        for _, t in ipairs(d.npcs or {}) do out({ "cnpc", t.tag, t.entry, t.desc or t.tag }) end
        for _, sid in ipairs(d.extraScenes or {}) do out({ "cscn", sid, (S and S.Exists(sid)) and 1 or 0 }) end
        local stages = {}
        for _, st in ipairs(d.stageOrder or {}) do
            stages[#stages + 1] = st
            -- точки этапа: из .story; у Lua-глав — cp_<этап> и точка просмотра этапа
            local list = (d.stagePoints or {})[st]
            if not list then
                list = {}
                for _, n in ipairs({ (d.stagePoint or {})[st], "cp_" .. st }) do
                    if n and (d.pointDesc or {})[n] ~= nil then list[#list + 1] = n end
                end
            end
            out({ "cst", st, ((d.stageTitle or {})[st] or ""):gsub("[~|]", "/"), table.concat(list, ",") })
        end
        out({ "chend", table.concat(stages, ",") })
        return false
    elseif sub == "list" then
        for id, d in pairs(Ch.defs) do
            local n = 0; for _ in pairs(Ch.LoadPoints(id)) do n = n + 1 end
            Msg(p, id .. " — " .. (d.title or "") .. " (" .. d.team .. ", карта " .. d.map .. ", точек " .. n .. ")")
        end
    elseif sub == "edit" then
        local d = Ch.defs[words[3] or ""]
        if not d then Msg(p, "Нет главы. .chapter list") return false end
        editing[low] = d.id
        Msg(p, "Правим точки главы " .. d.id .. ". Нужны: " .. table.concat(d.points or {}, ", "))
    elseif sub == "point" or sub == "delpoint" or sub == "points" or sub == "goto" then
        if not cur then Msg(p, "Сначала .chapter edit <id>") return false end
        local pts = Ch.LoadPoints(cur.id)
        local name = words[3]
        if sub == "points" then
            local names = {}
            for n, pt in pairs(pts) do names[#names + 1] = string.format("%s (r=%.0f)", n, pt.r or C.AREA_RADIUS) end
            table.sort(names)
            Msg(p, #names > 0 and table.concat(names, ", ") or "точек нет")
            return false
        end
        if not name or not name:match("^[%w_]+$") then Msg(p, "Имя точки: латиница, цифры, _") return false end
        if sub == "goto" then
            local pt = pts[name]
            if not pt then Msg(p, "Нет точки " .. name) return false end
            p:Teleport(cur.map, pt.x, pt.y, pt.z, pt.o or 0) -- карта главы: можно прыгнуть из Шаттрата
            return false
        end
        if sub == "delpoint" then pts[name] = nil
        else
            if p:GetMapId() ~= cur.map then Msg(p, "Глава на карте " .. cur.map .. ", а ты на " .. p:GetMapId()) return false end
            pts[name] = { x = p:GetX(), y = p:GetY(), z = p:GetZ(), o = p:GetO(), r = tonumber(words[4]) or C.AREA_RADIUS }
        end
        local ok, err = Ch.SavePoints(cur.id, pts)
        Msg(p, ok and ((sub == "delpoint" and "Удалена " or "Сохранена ") .. name) or ("Ошибка записи: " .. tostring(err)))
        if run and run.def.id == cur.id then run.points = pts end
    elseif sub == "go" then
        -- к началу главы (где появляется группа), с любой карты
        local d = Pick(words[3])
        if not d then Msg(p, "Нет главы. .chapter list") return false end
        editing[low] = d.id
        local pos = Ch.StartPos(d)
        if not pos then Msg(p, "У главы нет сцены " .. d.scene .. " и точки start") return false end
        if Ch.TeamOf(p) ~= d.team then
            Ch.SetTestTeam(p, d.team)
            Msg(p, "Ты теперь на стороне " .. (d.team == "horde" and "Орды" or "Альянса") .. " (тест). Вернуть: .chapter as off")
        end
        p:Teleport(d.map, pos.x, pos.y, pos.z, pos.o or 0)
        Msg(p, "Начало главы " .. (d.title or d.id))
    elseif sub == "test" then
        -- Быстрый тест с любой карты: перенос к главе, запуск, при желании сразу нужный этап
        -- .chapter test [глава] [этап]; без главы — текущая (можно сразу .chapter test boss)
        local d, stage = Ch.defs[words[3] or ""], words[4]
        if not d then d = Pick(nil); stage = words[3] end
        if not d then Msg(p, "Нет главы. .chapter list") return false end
        editing[low] = d.id
        if stage and not d.stages[stage] then Msg(p, "Нет этапа " .. stage) return false end
        if Ch.TeamOf(p) ~= d.team then
            Ch.SetTestTeam(p, d.team)
            Msg(p, "Ты теперь на стороне " .. (d.team == "horde" and "Орды" or "Альянса") .. " (тест). Вернуть: .chapter as off")
        end
        local function Go(pl)
            local r = Ch.RunOf(pl)
            if r then Ch.Stop(r, pl) end
            r = Ch.Start(pl, d)
            if not r then return end
            if stage and stage ~= (d.start or "start") then
                for _, g in pairs(r.groups) do r:Despawn(g.guids) end
                r.groups, r.enemies, r.waits, r.timers = {}, {}, {}, {}
                r:Stage(stage)
            end
            local pt = Ch.StagePoint(d, r.points, stage or d.start)
            if pt then pl:Teleport(d.map, pt.x, pt.y, pt.z, pt.o or 0) end
            Msg(pl, "Тест: " .. (d.title or d.id) .. (stage and (", этап " .. stage) or "") .. ". Враги не бьют GM в режиме .gm on — для боя .gm off")
        end
        if p:GetMapId() == d.map and p:GetInstanceId() ~= 0 then Go(p) return false end
        local pos = Ch.StartPos(d)
        if not pos then Msg(p, "У главы нет сцены " .. d.scene) return false end
        p:Teleport(d.map, pos.x, pos.y, pos.z, pos.o or 0)
        p:RegisterEvent(function(_, _, _, pl)
            if pl and pl:GetMapId() == d.map and pl:GetInstanceId() ~= 0 then Go(pl) end
        end, 3000, 1)
    elseif sub == "check" then
        local d = Pick(words[3])
        if d then Check(p, d) else Msg(p, "Нет главы") end
    elseif sub == "start" then
        if p:GetInstanceId() == 0 then Msg(p, "Глава идёт только в инстансе") return false end
        local d = Pick(words[3])
        if not d or d.map ~= p:GetMapId() then Msg(p, "Нет главы для этой карты") return false end
        if run then Ch.Stop(run, p) end
        Ch.Start(p, d)
        Msg(p, "Глава " .. d.id .. " запущена")
    elseif sub == "stage" then
        if not run then Msg(p, "Глава не идёт") return false end
        for _, g in pairs(run.groups) do run:Despawn(g.guids) end
        for _, w in ipairs(run.waits) do run:Unbeacon(w.beacon) end
        run.groups, run.enemies, run.waits, run.timers = {}, {}, {}, {}
        run:Stage(words[3] or run.stage)
        local pt = Ch.StagePoint(run.def, run.points, run.stage)
        if pt then p:Teleport(run.def.map, pt.x, pt.y, pt.z, pt.o or 0) end
    elseif sub == "beacon" then
        -- .chapter beacon <заклинание>|model <модель>|scale <n>|off — вид маяков на целях
        local cfg = BeaconCfg()
        local a1, a2 = (words[3] or ""):lower(), tonumber(words[4] or "")
        if a1 == "model" and a2 then cfg.display = a2
        elseif a1 == "scale" and a2 then cfg.scale = a2
        elseif a1 == "off" then cfg.spell = 0
        elseif tonumber(a1) then cfg.spell = tonumber(a1)
        else
            Msg(p, string.format("Маяк: модель %d, размер %.1f, аура %d. Команды: .chapter beacon <заклинание> | model <модель> | scale <n> | off",
                cfg.display, cfg.scale, cfg.spell or 0))
            return false
        end
        local f = io.open(BeaconCfgPath(), "w")
        if f then
            f:write(string.format("return { spell = %d, display = %d, scale = %.2f }\n", cfg.spell or 0, cfg.display, cfg.scale))
            f:close()
        end
        -- обновить маяки в идущих главах
        for _, run in pairs(Ch.runs) do
            for guid in pairs(run.beacons or {}) do
                local c = run:C(guid)
                if c then c:RemoveAllAuras(); DressBeacon(c, cfg) end
            end
        end
        Msg(p, string.format("Маяк сохранён: модель %d, размер %.1f, аура %d.", cfg.display, cfg.scale, cfg.spell or 0))
    elseif sub == "leave" then
        -- назад в Шаттрат к А'далу с любой карты
        local h = Chronicles.HubPoint and Chronicles.HubPoint()
        if not h then Msg(p, "Не знаю, где Шаттрат (нет точки хаба)") return false end
        p:Teleport(h.map, h.x, h.y, h.z, h.o or 0)
    elseif sub == "stop" then
        if run then Ch.Stop(run, p); Msg(p, "Глава остановлена") else Msg(p, "Глава здесь не идёт (ты в инстансе главы?)") end
    elseif sub == "allies" then
        -- Почему союзники не дерутся: кто записан бойцом, сторона, бой, ближайший враг
        if not run then Msg(p, "Глава здесь не идёт — союзники есть только в идущей главе (.chapter restart)") return false end
        local enemies = {}
        for _, g in pairs(run.groups) do for _, guid in ipairs(g.guids) do local c = run:C(guid); if c and c:IsAlive() then enemies[#enemies + 1] = c end end end
        local n = 0
        for _, guid in pairs(run.allies) do
            local a = run:C(guid)
            if a then
                n = n + 1
                local near, nd = nil, nil
                for _, e in ipairs(enemies) do local d = a:GetDistance(e); if not nd or d < nd then near, nd = e, d end end
                Msg(p, string.format("%s: сторона %d, %s, ближайший враг %s", a:GetName(), a:GetFaction(),
                    a:IsInCombat() and "в бою" or "не в бою", near and string.format("%s (сторона %d) в %.0f м", near:GetName(), near:GetFaction(), nd) or "нет"))
            end
        end
        if n == 0 then Msg(p, "Бойцов нет: в сцене главы нет NPC с меткой из allies с fight = true (метки: " .. table.concat(run.def.tags or {}, ", ") .. ")") end
        Msg(p, "Волн сейчас: " .. #enemies .. " врагов. Союзники сами видят врага за " .. C.ALLY_RANGE .. " м, бегут на помощь игроку за " .. C.ALLY_ASSIST .. " м")
    elseif sub == "clear" then
        -- Аварийная уборка инстанса: всё временное (созданное скриптами) в радиусе, даже если глава
        -- «потерялась» после reload ale (Lua забыл о ней, а NPC и объекты остались в мире)
        if p:GetInstanceId() == 0 then Msg(p, "Уборка — только внутри инстанса главы") return false end
        if run then Ch.Stop(run, p) end
        local r, n, g = tonumber(words[3]) or 2000, 0, 0
        for _, c in ipairs(p:GetCreaturesInRange(r) or {}) do
            if c:GetDBTableGUIDLow() == 0 and not c:IsPlayer() then c:DespawnOrUnsummon(0); n = n + 1 end
        end
        for _, o in ipairs(p:GetGameObjectsInRange(r) or {}) do
            if o:GetSpawnId() == 0 then o:Despawn(); g = g + 1 end
        end
        Msg(p, "Убрано: NPC " .. n .. ", объектов " .. g .. ". Запуск заново: .chapter restart")
    elseif sub == "restart" then
        -- заново с начала в этом же инстансе: всё убрать, поставить сцену, первый этап
        local d = (run and run.def) or Pick(words[3])
        if not d or d.map ~= p:GetMapId() or p:GetInstanceId() == 0 then Msg(p, "Перезапуск — внутри инстанса главы") return false end
        if run then Ch.Stop(run, p) end
        for _, c in ipairs(p:GetCreaturesInRange(2000) or {}) do -- остатки «потерянной» главы (после reload ale)
            if c:GetDBTableGUIDLow() == 0 and not c:IsPlayer() then c:DespawnOrUnsummon(0) end
        end
        for _, o in ipairs(p:GetGameObjectsInRange(2000) or {}) do
            if o:GetSpawnId() == 0 then o:Despawn() end
        end
        Ch.Start(p, d)
        Msg(p, "Глава " .. (d.title or d.id) .. " перезапущена с начала")
    elseif sub == "as" then
        local t = (words[3] or ""):lower()
        local team = (t == "horde" or t == "орда") and "horde" or ((t == "alliance" or t == "альянс") and "alliance") or nil
        if not team and t ~= "off" then Msg(p, "Пример: .chapter as horde | alliance | off") return false end
        local set = Ch.SetTestTeam(p, team)
        Msg(p, set and ("Тест за " .. (set == "horde" and "Орду" or "Альянс") .. ": свои NPC не нападают, враги главы — да. Вернуть: .chapter as off")
            or "Ты снова за свою фракцию.")
        if run then Msg(p, "Глава уже идёт: .chapter restart, чтобы её NPC тоже сменили сторону") end
    elseif sub == "reset" or sub == "complete" or sub == "progress" then
        -- прогресс глав: на выбранного игрока, иначе на себя
        local sel = p:GetSelection()
        local t = (sel and sel:ToPlayer()) or p
        if sub == "progress" then
            local w = (words[3] or ""):lower()
            local team = (w == "horde" or w == "орда") and "horde" or ((w == "alliance" or w == "альянс") and "alliance") or Ch.TeamOf(t)
            local nextDef = Ch.DefFor(t)
            Msg(p, t:GetName() .. ", цепочка " .. (team == "horde" and "Орды" or "Альянса") .. ":")
            for i, d in ipairs(Ch.Ordered(team)) do
                Msg(p, i .. ". " .. d.id .. " «" .. (d.title or d.id) .. "» — " .. (Ch.Done(t, d) and "пройдена" or "не пройдена") ..
                    (nextDef == d and "  ← портал А'дала ведёт сюда" or ""))
            end
            return false
        end
        local d = Ch.defs[words[3] or ""]
        if not d and run then d = run.def end
        if not (d and d.quest) then Msg(p, "Пример: .chapter " .. sub .. " ch1_horde  (список: .chapter progress)") return false end
        local q = d.quest
        if sub == "reset" then
            t:RemoveQuest(q) -- снимает и из журнала, и из сданных
            Msg(p, t:GetName() .. ": глава " .. d.id .. " снова не пройдена")
        else
            if not t:GetQuestRewardStatus(q) then
                if t:GetQuestStatus(q) == 0 then t:AddQuest(q) end
                t:CompleteQuest(q)
                t:RewardQuest(q)
            end
            Msg(p, t:GetName() .. ": глава " .. d.id .. (t:GetQuestRewardStatus(q) and " засчитана" or " не засчитана (журнал полон?)"))
        end
        local nd = Ch.DefFor(t)
        Msg(p, "Портал А'дала теперь ведёт в: " .. (nd and nd.id or "—"))
    elseif sub == "quest" then
        -- задание главы в журнал без проверки расы (у задания Альянса расы только Альянса — орку его не дают)
        local d = run and run.def or Pick(words[3])
        if not (d and d.quest) then Msg(p, "У главы нет задания. .chapter quest <глава>") return false end
        if p:HasQuest(d.quest) then Msg(p, "Задание " .. d.quest .. " уже в журнале") return false end
        p:AddQuest(d.quest)
        Msg(p, p:HasQuest(d.quest) and ("Задание главы " .. d.quest .. " в журнале") or ("Не вышло: журнал полон или задание уже сдано (.quest remove " .. d.quest .. ")"))
    elseif sub == "status" then
        if not run then Msg(p, "Глава не идёт") return false end
        local g = 0; for _ in pairs(run.groups) do g = g + 1 end
        Msg(p, run.def.id .. ": этап " .. tostring(run.stage) .. ", волн в бою " .. g .. ", ожиданий " .. #run.waits .. ", таймеров " .. #run.timers)
        -- подробно: чего ждёт глава и когда сработают таймеры
        for _, w in ipairs(run.waits) do
            local what = w.kind == "area" and ("игрока в точке (" .. string.format("%.0f, %.0f", w.p.x, w.p.y) .. ")")
                or w.kind == "home" and ("пока " .. tostring(w.who) .. " дойдёт до места" ..
                    (w.till and string.format(", не дольше %d с", math.max(0, math.ceil((w.till - run.tick) / TICKS_PER_SEC))) or ""))
                or (w.kind == "hp" or w.kind == "hp_who") and ("здоровья " .. tostring(w.who or "") .. " ≤ " .. tostring(w.pct) .. "%")
                or w.kind
            Msg(p, "  ждёт: " .. what)
        end
        for _, t in ipairs(run.timers) do
            Msg(p, string.format("  таймер через %d с", math.max(0, math.ceil((t.at - run.tick) / TICKS_PER_SEC))))
        end
        for name, gr in pairs(run.groups) do
            local alive = 0
            for _, gg in ipairs(gr.guids) do local u = run:C(gg); if u and u:IsAlive() then alive = alive + 1 end end
            Msg(p, "  волна " .. name .. ": живых " .. alive .. " из " .. #gr.guids)
        end
        local np, gm = 0, 0
        for _, pl in ipairs(run:Players(true)) do np = np + 1; if pl:IsGM() then gm = gm + 1 end end
        Msg(p, "  игроков " .. np .. (gm > 0 and (", из них в режиме GM " .. gm .. " (враги их не трогают)") or ""))
        if run.lastError then Msg(p, "  |cffff4040последняя ошибка:|r " .. run.lastError) end
    else
        for line in HELP:gmatch("[^\n]+") do Msg(p, line) end
    end
    return false
end
-- Ошибка в команде не должна превращаться в «команда не существует» от ядра: показать её GM
RegisterPlayerEvent(42, function(e, player, command, ...)
    local ok, res = pcall(OnCommand, e, player, command, ...)
    if ok then return res end
    print("[Chronicles] ошибка команды «" .. tostring(command) .. "»: " .. tostring(res))
    if player then player:SendBroadcastMessage("|cffff4040[Ошибка]|r ." .. tostring(command) .. ": " .. tostring(res)) end
    return false
end)

print("[Chronicles] chapters/_engine.lua loaded")
