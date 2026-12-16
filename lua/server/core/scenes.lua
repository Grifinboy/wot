--[[
  Хроники Азерота — сцены: загрузка, сохранение, расстановка.

  Сцена — Lua-файл lua/server/scenes/<id>.scene вида:
    return {
      id = "prologue_horde", map = 1,
      anchor = { x = .., y = .., z = .., o = .. },           -- где стоит персонаж
      npcs = {
        { entry = 3030, x = .., y = .., z = .., o = .., tag = "elder", name = "Старейшина",
          display = 3816, scale = 1.1, emote = 468,
          cast = 24173, castTarget = "soul", castEvery = 0,     -- каст: на душу/на себя, повтор (сек)
          equip = { 1234, 0, 0 }, auras = { 12345 } },          -- оружие (правая, левая, дальний бой), ауры
      },
      objects = {
        { entry = 180000, x = .., y = .., z = .., o = .. },
      },
    }
  Расширение .scene выбрано специально: ALE загружает только .lua/.ext, поэтому
  файлы сцен не выполняются как скрипты, их читает только этот модуль.
]]
Chronicles = Chronicles or {}
local Scenes = {}
Chronicles.Scenes = Scenes

-- Папка сцен рядом с папкой этого модуля: <root>/scenes
local src = debug.getinfo(1, "S").source:gsub("^@", "")
local ROOT = src:match("^(.*)/[^/]+/[^/]+$") or "lua_scripts/chronicles"
Scenes.DIR = ROOT .. "/scenes"

local SUMMON_MANUAL = 8
local FACTION_FRIENDLY = 35

local function path(id)
    return Scenes.DIR .. "/" .. id .. ".scene"
end

function Scenes.Exists(id)
    local f = io.open(path(id), "r")
    if f then f:close() return true end
    return false
end

-- Список id сохранённых сцен (по файлам *.scene в папке сцен)
function Scenes.List()
    local ids = {}
    local h = io.popen('ls -1 "' .. Scenes.DIR .. '" 2>/dev/null')
    if h then
        for line in h:lines() do
            local id = line:match("^([%w_%-]+)%.scene$")
            if id then table.insert(ids, id) end
        end
        h:close()
    end
    table.sort(ids)
    return ids
end

function Scenes.Remove(id)
    return os.remove(path(id))
end

function Scenes.Load(id)
    local chunk, err = loadfile(path(id))
    if not chunk then return nil, err end
    local ok, data = pcall(chunk)
    if not ok or type(data) ~= "table" then return nil, tostring(data) end
    data.npcs = data.npcs or {}
    data.objects = data.objects or {}
    return data
end

local function num(v) return string.format("%.3f", v or 0) end

local function writeEntity(lines, e, isNpc)
    local parts = { "entry = " .. e.entry, "x = " .. num(e.x), "y = " .. num(e.y), "z = " .. num(e.z),
                    "o = " .. num((e.o or 0) % (2 * math.pi)) }
    if e.tag then table.insert(parts, "tag = " .. string.format("%q", e.tag)) end
    if isNpc then
        if e.name then table.insert(parts, "name = " .. string.format("%q", e.name)) end
        if e.subname and e.subname ~= "" then table.insert(parts, "subname = " .. string.format("%q", e.subname)) end
        if e.display then table.insert(parts, "display = " .. e.display) end
        if e.scale and e.scale ~= 1 then table.insert(parts, "scale = " .. num(e.scale)) end
        if e.emote and e.emote ~= 0 then table.insert(parts, "emote = " .. e.emote) end
        if e.ai then table.insert(parts, "ai = " .. string.format("%q", e.ai)) end
        if e.cast and e.cast ~= 0 then
            table.insert(parts, "cast = " .. e.cast)
            table.insert(parts, "castTarget = " .. string.format("%q", e.castTarget or "soul"))
            if e.castEvery and e.castEvery > 0 then table.insert(parts, "castEvery = " .. e.castEvery) end
        end
        if e.equip and (e.equip[1] or 0) + (e.equip[2] or 0) + (e.equip[3] or 0) > 0 then
            table.insert(parts, string.format("equip = { %d, %d, %d }", e.equip[1] or 0, e.equip[2] or 0, e.equip[3] or 0))
        end
        if e.auras and #e.auras > 0 then
            table.insert(parts, "auras = { " .. table.concat(e.auras, ", ") .. " }")
        end
    end
    table.insert(lines, "    { " .. table.concat(parts, ", ") .. " },")
end

function Scenes.Save(data)
    local lines = {
        "-- Сцена «" .. data.id .. "». Создано редактором .scene, можно править вручную.",
        "return {",
        "  id = " .. string.format("%q", data.id) .. ", map = " .. data.map .. ",",
    }
    if data.anchor then
        table.insert(lines, "  anchor = { x = " .. num(data.anchor.x) .. ", y = " .. num(data.anchor.y) ..
            ", z = " .. num(data.anchor.z) .. ", o = " .. num(data.anchor.o) .. " },")
    end
    table.insert(lines, "  npcs = {")
    for _, e in ipairs(data.npcs) do writeEntity(lines, e, true) end
    table.insert(lines, "  },")
    table.insert(lines, "  objects = {")
    for _, e in ipairs(data.objects) do writeEntity(lines, e, false) end
    table.insert(lines, "  },")
    table.insert(lines, "}")

    local f, err = io.open(path(data.id), "w")
    if not f then return false, err end
    f:write(table.concat(lines, "\n"), "\n")
    f:close()
    return true
end

-- Речь NPC собственным пакетом SMSG_MESSAGECHAT (как ChatHandler::BuildChatPacket, без адресата).
-- Сейчас не используется: облачко не появилось и так, а имя NPC в пакете не переводится на язык клиента.
local SMSG_MESSAGECHAT = 0x096
local CHAT_MSG_MONSTER_SAY, CHAT_MSG_MONSTER_YELL = 0x0C, 0x0E

function Scenes.Say(c, text, yell)
    local name = c:GetName() or ""
    local pkt = CreatePacket(SMSG_MESSAGECHAT, 40 + #name + #text)
    pkt:WriteUByte(yell and CHAT_MSG_MONSTER_YELL or CHAT_MSG_MONSTER_SAY)
    pkt:WriteULong(0)              -- язык: всеобщий
    pkt:WriteGUID(c:GetGUID())     -- кто говорит
    pkt:WriteULong(0)              -- флаги
    pkt:WriteULong(#name + 1)
    pkt:WriteString(name)
    pkt:WriteGUID(0)               -- адресата нет
    pkt:WriteULong(#text + 1)
    pkt:WriteString(text)
    pkt:WriteUByte(0)              -- chat tag
    c:SendPacket(pkt)              -- всем игрокам, которые видят NPC
end

-- Речь NPC с облачком. Проверено .scene bubble (вариант 3): MONSTER_SAY от NPC, язык 0, без адресата,
-- отправленный КАЖДОМУ игроку рядом лично (session->SendPacket) — облачко над NPC появляется.
-- name — имя в чате («Старейшина Тахо говорит: …»); по умолчанию имя NPC.
Scenes.BUBBLE_RANGE = 40

function Scenes.SayBubble(c, text, name, yell)
    name = name or c:GetName() or ""
    local function build()
        local pkt = CreatePacket(SMSG_MESSAGECHAT, 40 + #name + #text)
        pkt:WriteUByte(yell and CHAT_MSG_MONSTER_YELL or CHAT_MSG_MONSTER_SAY)
        pkt:WriteULong(0)              -- язык: всеобщий
        pkt:WriteGUID(c:GetGUID())     -- говорит NPC
        pkt:WriteULong(0)
        pkt:WriteULong(#name + 1)
        pkt:WriteString(name)
        pkt:WriteGUID(0)               -- без адресата
        pkt:WriteULong(#text + 1)
        pkt:WriteString(text)
        pkt:WriteUByte(0)
        return pkt
    end
    for _, pl in ipairs(c:GetPlayersInRange(Scenes.BUBBLE_RANGE, 0, 0) or {}) do
        pl:SendPacket(build(), true)   -- лично каждому
    end
end

-- Речь NPC «как игрок»: белый текст в чате, как у /с: «Старейшина Тахо говорит: …».
-- Клиент 3.3.5 берёт имя говорящего игрока из своего кэша имён и принимает туда только GUID игроков.
-- Поэтому реплика идёт от «подставного игрока» — GUID игрока, которого нет на сервере, — а перед ней
-- клиенту сообщается имя этого GUID (SMSG_NAME_QUERY_RESPONSE). У каждого имени свой GUID, чтобы
-- переименование не упиралось в кэш клиента.
local SMSG_NAME_QUERY_RESPONSE = 0x051
local CHAT_MSG_SAY = 0x01
local FAKE_GUID_BASE = 0x7F000000 -- далеко за пределами реальных номеров персонажей

local function FakeGuid(name)
    local h = 0
    for i = 1, #name do h = (h * 31 + name:byte(i)) % 0xFFFFF end
    return FAKE_GUID_BASE + h
end

local function WritePackedLow(pkt, low)
    local b = { low % 256, math.floor(low / 256) % 256, math.floor(low / 65536) % 256, math.floor(low / 16777216) % 256 }
    local mask = 0
    for i = 1, 4 do if b[i] ~= 0 then mask = mask + 2 ^ (i - 1) end end
    pkt:WriteUByte(mask)
    for i = 1, 4 do if b[i] ~= 0 then pkt:WriteUByte(b[i]) end end
end

-- look = { race = 6, gender = 0, class = 7 } — для карточки имени при наведении (не обязательно)
function Scenes.SayAsPlayer(c, text, name, look)
    name = name or c:GetName() or "?"
    look = look or {}
    local guid = FakeGuid(name)

    local q = CreatePacket(SMSG_NAME_QUERY_RESPONSE, 32 + #name)
    WritePackedLow(q, guid)
    q:WriteUByte(0)                 -- имя известно
    q:WriteString(name)
    q:WriteString("")               -- игровой мир
    q:WriteUByte(look.race or 6)
    q:WriteUByte(look.gender or 0)
    q:WriteUByte(look.class or 7)
    q:WriteUByte(0)                 -- склонений нет
    c:SendPacket(q)                 -- всем, кто видит NPC

    local pkt = CreatePacket(SMSG_MESSAGECHAT, 32 + #text)
    pkt:WriteUByte(CHAT_MSG_SAY)
    pkt:WriteULong(0)               -- язык: всеобщий
    pkt:WriteGUID(guid)             -- «подставной игрок»
    pkt:WriteULong(0)               -- флаги
    pkt:WriteGUID(guid)             -- адресат речи игрока — он сам
    pkt:WriteULong(#text + 1)
    pkt:WriteString(text)
    pkt:WriteUByte(0)               -- chat tag
    c:SendPacket(pkt)
end

-- Каст NPC: на душу (soul — игрок, для которого играется сцена) или на себя (self).
-- castEvery > 0 — повторять каждые N секунд, пока NPC существует.
function Scenes.StartCast(c, e, soul)
    if not e.cast or e.cast == 0 then return end
    local spell, toSoul = e.cast, (e.castTarget or "soul") == "soul"
    local soulGuid = soul and soul:GetGUID()
    local function cast(cr)
        local target = cr
        if toSoul then target = soulGuid and cr:GetMap():GetWorldObject(soulGuid) end
        if target then cr:CastSpell(target, spell, true) end
    end
    cast(c)
    if e.castEvery and e.castEvery > 0 then
        c:RegisterEvent(function(_, _, _, cr) if cr then cast(cr) end end, e.castEvery * 1000, 0)
    end
end

-- Применить внешний вид и поведение NPC сцены (без SQL: всё на лету)
function Scenes.ApplyNpc(c, e, phase, soul)
    c:SetFaction(FACTION_FRIENDLY)
    c:SetNPCFlags(0)                      -- без меню наставника/торговца
    if e.display then c:SetDisplayId(e.display) end
    if e.scale then c:SetScale(e.scale) end
    c:EmoteState(e.emote or 0)
    if phase then c:SetPhaseMask(phase, true) end
    if e.equip then c:SetEquipmentSlots(e.equip[1] or 0, e.equip[2] or 0, e.equip[3] or 0) end -- оружие в руках
    for _, a in ipairs(e.auras or {}) do c:AddAura(a, c) end                                    -- постоянные ауры
    Scenes.StartCast(c, e, soul)
    if e.ai and Chronicles.Ai then Chronicles.Ai.Enable(c, e.ai) end -- «живой» NPC (роль из ai/personas.lua)
end

-- owner — игрок, рядом с которым ставится сцена; он же «душа» для кастов на душу.
-- (Пробовали ставить без хозяина через PerformIngameSpawn: такие NPC не удалялись и не выделялись.)
function Scenes.SpawnNpc(owner, e, phase)
    local c = owner:SpawnCreature(e.entry, e.x, e.y, e.z, e.o, SUMMON_MANUAL)
    if not c then
        print("[Chronicles] scenes: не удалось создать NPC " .. tostring(e.entry))
        return nil
    end
    Scenes.ApplyNpc(c, e, phase, owner)
    return c
end

function Scenes.SpawnObject(owner, e, phase)
    local go = owner:SummonGameObject(e.entry, e.x, e.y, e.z, e.o, 0)
    if not go then
        print("[Chronicles] scenes: не удалось создать объект " .. tostring(e.entry))
        return nil
    end
    if phase then go:SetPhaseMask(phase, true) end
    return go
end

-- Расставить всю сцену. Возвращает { guids = {...}, tags = { tag = guid } }.
-- onNpc(c, e) вызывается сразу после создания каждого NPC: в этот момент объект точно действителен,
-- поэтому на нём удобно сразу повесить таймеры реплик и кастов (c:RegisterEvent).
function Scenes.Spawn(owner, data, phase, onNpc)
    local res = { guids = {}, tags = {} }
    for _, e in ipairs(data.npcs) do
        local c = Scenes.SpawnNpc(owner, e, phase)
        if c then
            table.insert(res.guids, c:GetGUID())
            if e.tag then res.tags[e.tag] = c:GetGUID() end
            if onNpc then onNpc(c, e) end
        end
    end
    for _, e in ipairs(data.objects) do
        local go = Scenes.SpawnObject(owner, e, phase)
        if go then table.insert(res.guids, go:GetGUID()) end
    end
    return res
end

function Scenes.Despawn(owner, guids)
    local map = owner:GetMap()
    for _, guid in ipairs(guids or {}) do
        local obj = map:GetWorldObject(guid)
        if obj then
            local c = obj:ToCreature()
            if c then c:DespawnOrUnsummon(0) else
                local go = obj:ToGameObject()
                if go then go:Despawn() end
            end
        end
    end
end

print("[Chronicles] scenes.lua loaded, папка сцен: " .. Scenes.DIR)
