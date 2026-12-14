--[[
  Хроники Азерота — сцены: загрузка, сохранение, расстановка.

  Сцена — Lua-файл lua/server/scenes/<id>.scene вида:
    return {
      id = "prologue_horde", map = 1,
      anchor = { x = .., y = .., z = .., o = .. },           -- где стоит персонаж
      npcs = {
        { entry = 3030, x = .., y = .., z = .., o = .., tag = "elder",
          display = 3816, scale = 1.1, emote = 468 },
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
        if e.display then table.insert(parts, "display = " .. e.display) end
        if e.scale and e.scale ~= 1 then table.insert(parts, "scale = " .. num(e.scale)) end
        if e.emote and e.emote ~= 0 then table.insert(parts, "emote = " .. e.emote) end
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

-- Применить внешний вид и поведение NPC сцены (без SQL: всё на лету)
function Scenes.ApplyNpc(c, e, phase)
    c:SetFaction(FACTION_FRIENDLY)
    c:SetNPCFlags(0)                      -- без меню наставника/торговца
    if e.display then c:SetDisplayId(e.display) end
    if e.scale then c:SetScale(e.scale) end
    c:EmoteState(e.emote or 0)
    if phase then c:SetPhaseMask(phase, true) end
end

function Scenes.SpawnNpc(owner, e, phase)
    local c = owner:SpawnCreature(e.entry, e.x, e.y, e.z, e.o, SUMMON_MANUAL)
    if not c then
        print("[Chronicles] scenes: не удалось создать NPC " .. tostring(e.entry))
        return nil
    end
    Scenes.ApplyNpc(c, e, phase)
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

-- Расставить всю сцену. Возвращает { guids = {...}, tags = { tag = guid } }
function Scenes.Spawn(owner, data, phase)
    local res = { guids = {}, tags = {} }
    for _, e in ipairs(data.npcs) do
        local c = Scenes.SpawnNpc(owner, e, phase)
        if c then
            table.insert(res.guids, c:GetGUID())
            if e.tag then res.tags[e.tag] = c:GetGUID() end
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
