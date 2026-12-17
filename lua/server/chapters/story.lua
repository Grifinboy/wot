--[[
  Хроники Азерота — главы из файлов .story (JSON) без кода.
  Файлы: lua/server/stories/<id>.story. Собираются в веб-панели (схема) или правятся вручную.
  Движок тот же (_engine.lua): этапы, точки, волны, перерождение. Описание формата — docs/story.md.

  Глава = этапы, у этапа — правила «когда → сделать».
    when: start | area {point} | home {who, timeout} (союзник дошёл до своего места) | wave_cleared {wave} | health {who, pct} | counter {counter, n}
    do:   say {who, text, yell} | wave {name, units = [{enemy, count}], from, march}
          spawn {entry, point, tag} | scene {id} | credit {entry} | count {counter}
          move {who, point} | retreat {who, point, after} | floor {who, pct} | cast {who, spell}
          despawn {who} | kill {who} | stage {id} | finish
    у каждого действия delay — пауза в секундах от срабатывания правила.
  who — метка NPC (сцены или spawn) или имя волны.

  GM: .story reload — перечитать файлы (или reload ale); .story list — список.
]]
Chronicles = Chronicles or {}
local Ch = Chronicles.Chapters
if not Ch then print("[Chronicles] story.lua: нет движка глав (_engine.lua)") return end

local St = {}
Chronicles.Story = St
St.DIR = Ch.DIR:gsub("/chapters/points$", "/stories")

local function Json()
    if not Chronicles.Json then
        local core = Ch.DIR:gsub("/chapters/points$", "/core/json.lua")
        pcall(dofile, core)
    end
    return Chronicles.Json
end

function St.List()
    local ids = {}
    local h = io.popen('ls -1 "' .. St.DIR .. '" 2>/dev/null')
    if h then
        for line in h:lines() do
            local id = line:match("^([%w_%-]+)%.story$")
            if id then ids[#ids + 1] = id end
        end
        h:close()
    end
    table.sort(ids)
    return ids
end

function St.Read(id)
    local f = io.open(St.DIR .. "/" .. id .. ".story", "r")
    if not f then return nil, "нет файла" end
    local text = f:read("*a")
    f:close()
    return text
end

function St.Load(id)
    local text, err = St.Read(id)
    if not text then return nil, err end
    local J = Json()
    if not J then return nil, "нет json.lua" end
    local data, e = J.decode(text)
    if type(data) ~= "table" then return nil, "ошибка JSON: " .. tostring(e) end
    return data
end

------------------------------------------------------------------------
-- Исполнение правил
------------------------------------------------------------------------
local Act = {}

local function Pt(r, name) return name and r.points[name] end

function Act.say(r, a) if a.yell then r:Yell(a.who, a.text or "") else r:Say(a.who, a.text or "") end end
function Act.scene(r, a) r:SpawnScene(a.id) end
function Act.credit(r, a) for _, p in ipairs(r:Players()) do p:KilledMonsterCredit(a.entry) end end
function Act.stage(r, a) r:Stage(a.id) end
function Act.finish(r) r:Finish() end
function Act.kill(r, a) r:Kill(a.who) end
function Act.spawn(r, a) r:Spawn(a.entry, a.point, { tag = a.tag, count = a.count }) end

function Act.count(r, a, story)
    r.counters[a.counter] = (r.counters[a.counter] or 0) + 1
    story.Fire(r, "counter", function(w) return w.counter == a.counter and r.counters[a.counter] >= (w.n or 1) end)
end

function Act.wave(r, a, story)
    local spec = { march = a.march }
    if spec.march == nil then spec.march = true end
    for _, u in ipairs(a.units or {}) do
        local en = (story.data.enemies or {})[u.enemy] or {}
        spec[#spec + 1] = { en.entry or tonumber(u.enemy), u.count or 1, abilities = en.abilities }
    end
    local name = a.name or ("wave" .. r.tick)
    r:Wave(name, spec, a.from, function(r1)
        story.Fire(r1, "wave_cleared", function(w) return w.wave == name end)
    end)
end

function Act.move(r, a)
    local c, p = r:Who(a.who), Pt(r, a.point)
    if c and p then c:MoveTo(1, p.x, p.y, p.z, true) end
end

function Act.cast(r, a)
    local c = r:Who(a.who)
    if c then c:CastSpell(c:GetVictim() or c, a.spell, true) end
end

function Act.floor(r, a)
    local c = r:Who(a.who)
    if c then r.floors = r.floors or {}; r.floors[c:GetGUIDLow()] = a.pct or 25 end
end

function Act.despawn(r, a)
    local c = r:Who(a.who)
    if c then c:DespawnOrUnsummon(0) end
end

-- Отступление: выходит из боя, больше не враг (волна не ждёт его гибели), уходит к точке и исчезает
function Act.retreat(r, a)
    local c = r:Who(a.who)
    if not c then return end
    for name, g in pairs(r.groups) do
        for _, guid in ipairs(g.guids) do if guid == c:GetGUID() then r.groups[name] = nil end end
    end
    c:SetFaction(35); c:ClearInCombat(); c:SetReactState(0)
    local p = Pt(r, a.point)
    if p then c:MoveTo(1, p.x, p.y, p.z, true) end
    local guid = c:GetGUID()
    r:After(a.after or 6, function(r2)
        local cc = r2:C(guid)
        if cc then cc:DespawnOrUnsummon(0) end
    end)
end

local function RunActions(r, list, story)
    for _, a in ipairs(list or {}) do
        local fn = Act[a.type]
        if not fn then r:Warn("story: неизвестное действие " .. tostring(a.type))
        else
            local function go(rr)
                local ok, err = pcall(fn, rr, a, story)
                if not ok then rr:Warn("story: " .. a.type .. ": " .. tostring(err)) end
            end
            if (a.delay or 0) > 0 then r:After(a.delay, go) else go(r) end
        end
    end
end

-- Собрать def для движка из данных .story
function St.Build(data)
    local story = { data = data }
    local stagesById = {}
    for _, s in ipairs(data.stages or {}) do stagesById[s.id] = s end

    -- Сработать правилам текущего этапа данного типа (каждое — один раз за этап)
    function story.Fire(r, kind, match)
        local s = stagesById[r.stage]
        if not s then return end
        r.fired = r.fired or {}
        for i, rule in ipairs(s.rules or {}) do
            local w = rule.when or {}
            local key = r.stageGen .. ":" .. i
            if w.type == kind and not r.fired[key] and (not match or match(w)) then
                r.fired[key] = true
                RunActions(r, rule["do"], story)
            end
        end
    end

    local def = {
        id = data.id, title = data.title, team = data.team, map = data.map, scene = data.scene, level = data.level,
        quest = data.quest, start = data.start or (data.stages and data.stages[1] and data.stages[1].id),
        extraScenes = data.extraScenes, allies = data.allies or {}, reward = data.reward,
        tags = {}, npcs = data.npcs or {}, pointDesc = {}, points = {}, stageOrder = {},
        stagePoint = data.stagePoint or {}, stages = {}, story = true, stageTitle = {},
        allyLeash = data.allyLeash, enemyFaction = data.enemyFaction, enemyEntries = {},
    }
    for _, en in pairs(data.enemies or {}) do if en.entry then def.enemyEntries[#def.enemyEntries + 1] = en.entry end end
    for _, n in ipairs(data.npcs or {}) do def.tags[#def.tags + 1] = n.tag end
    for _, p in ipairs(data.points or {}) do
        def.points[#def.points + 1] = p.name
        def.pointDesc[p.name] = p.desc
        if p.x and p.y and p.z then -- координаты по умолчанию (пока точку не поставили в игре)
            def.pointDefaults = def.pointDefaults or {}
            def.pointDefaults[p.name] = { x = p.x, y = p.y, z = p.z, o = p.o or 0, r = p.r or 6 }
        end
    end
    -- точки каждого этапа (для дерева в билдере): из правил этапа, его cp_ и stagePoint
    def.stagePoints = {}
    for _, s in ipairs(data.stages or {}) do
        local list, seen = {}, {}
        local function add(n) if n and def.pointDesc[n] ~= nil and not seen[n] then seen[n] = true; list[#list + 1] = n end end
        if s.id == def.start then add("arrive"); add("exit") end -- откуда начинается глава
        add((data.stagePoint or {})[s.id]); add("cp_" .. s.id)
        for _, rule in ipairs(s.rules or {}) do
            add((rule.when or {}).point)
            for _, a in ipairs(rule["do"] or {}) do add(a.point); add(a.from) end
        end
        def.stagePoints[s.id] = list
    end
    for _, s in ipairs(data.stages or {}) do
        def.stageOrder[#def.stageOrder + 1] = s.id
        def.stageTitle[s.id] = s.title
        def.stages[s.id] = function(r)
            for i, rule in ipairs(s.rules or {}) do
                local w = rule.when or {}
                local key = r.stageGen .. ":" .. i
                local function fire(rr)
                    rr.fired = rr.fired or {}
                    if rr.fired[key] then return end
                    rr.fired[key] = true
                    RunActions(rr, rule["do"], story)
                end
                if w.type == "area" then r:OnArea(w.point, function(rr) fire(rr) end)
                elseif w.type == "home" then r:OnHome(w.who or "grosh", function(rr) fire(rr) end, w.timeout or 30)
                elseif w.type == "health" then r:OnHealthOf(w.who, w.pct or 50, function(rr) fire(rr) end)
                end
            end
            story.Fire(r, "start")
        end
    end
    return def
end

local guarded = {}
function St.LoadAll()
    local n, errs = 0, {}
    for _, id in ipairs(St.List()) do
        local data, err = St.Load(id)
        if data and data.id then
            if data.disabled then
                Ch.defs[data.id] = nil
            else
                local ok, def = pcall(St.Build, data)
                if ok then
                    Ch.Register(def)
                    n = n + 1
                    for _, e in ipairs(data.guard or {}) do
                        if not guarded[e] then guarded[e] = true; Ch.RegisterDamageGuard(e) end
                    end
                else errs[#errs + 1] = id .. ": " .. tostring(def) end
            end
        else
            errs[#errs + 1] = id .. ": " .. tostring(err)
        end
    end
    return n, errs
end

------------------------------------------------------------------------
-- GM-команды (.story) — для панели и проверки
------------------------------------------------------------------------
local function OnCommand(_, player, command)
    if not player or not command then return end
    local words = {}
    for w in command:gsub("^%s*%.?", ""):gmatch("%S+") do words[#words + 1] = w end
    if (words[1] or ""):lower() ~= "story" then return end
    if player:GetGMRank() < 1 then return end
    local sub = (words[2] or "list"):lower()
    if sub == "reload" then
        local n, errs = St.LoadAll()
        player:SendBroadcastMessage("|cff88ff88[Сюжет]|r Загружено глав из .story: " .. n)
        for _, e in ipairs(errs) do player:SendBroadcastMessage("|cffff6060[Сюжет]|r " .. e) end
    else
        local ids = St.List()
        player:SendBroadcastMessage("|cff88ff88[Сюжет]|r Файлы .story: " .. (#ids > 0 and table.concat(ids, ", ") or "нет"))
    end
    return false
end
RegisterPlayerEvent(42, OnCommand)

local n, errs = St.LoadAll()
for _, e in ipairs(errs) do print("[Chronicles] story: " .. e) end
print("[Chronicles] chapters/story.lua loaded, глав из .story: " .. n)
