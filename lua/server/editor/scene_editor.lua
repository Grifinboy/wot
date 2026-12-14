--[[
  Хроники Азерота — редактор сцен прямо в игре (только GM).
  Расставляешь NPC и объекты командами, сцена сохраняется в lua/server/scenes/<id>.scene.

  .scene help                     список команд
  .scene new <id>                 новая сцена на текущей карте (точка персонажа = твоё место)
  .scene edit <id>                открыть сохранённую сцену и расставить её
  .scene anchor                   точка, где будет стоять персонаж игрока = твоё место
  .scene npc <entry> [tag]        поставить NPC на твоё место, лицом туда же, куда смотришь ты
  .scene ring <entry> <n> <r> [анимация]  n NPC кругом радиуса r вокруг точки персонажа, лицом в центр
  .scene emoteall <n>             анимация всем NPC сцены (468 = руки вверх)
  .scene obj <entry>              поставить объект (gameobject) на твоё место
  .scene sel                      выбрать ближайший к тебе NPC/объект сцены
  .scene tag <имя>                метка выбранного NPC (для сценария: elder и т. п.)
  .scene emote <n>                анимация выбранного NPC (468 = каст с поднятыми руками, 0 = нет)
  .scene model <displayId>        модель выбранного NPC
  .scene scale <n>                размер выбранного NPC
  .scene move                     перенести выбранное на твоё место
  .scene face                     развернуть выбранное лицом к тебе
  .scene del                      удалить выбранное
  .scene list                     что есть в сцене
  .scene save                     сохранить в файл
  .scene stop                     убрать расставленное (несохранённое пропадёт)
]]
local Scenes -- Chronicles.Scenes; берётся при первой команде (порядок загрузки файлов не гарантирован)
local EV_COMMAND = 42
local unpack = table.unpack or unpack

local edit = {} -- [guidLow] = { data, npcGuids = {}, objGuids = {}, sel = { kind, i } }

local function Msg(p, text) p:SendBroadcastMessage("|cff88ff88[Сцена]|r " .. text) end

local function Pos(p) return { x = p:GetX(), y = p:GetY(), z = p:GetZ(), o = p:GetO() } end

local function Unit(p, guid) return guid and p:GetMap():GetWorldObject(guid) end

local function Respawn(p, st, i)
    local e = st.data.npcs[i]
    Scenes.Despawn(p, { st.npcGuids[i] })
    local c = Scenes.SpawnNpc(p, e)
    st.npcGuids[i] = c and c:GetGUID() or nil
end

local function RespawnObj(p, st, i)
    Scenes.Despawn(p, { st.objGuids[i] })
    local go = Scenes.SpawnObject(p, st.data.objects[i])
    st.objGuids[i] = go and go:GetGUID() or nil
end

local function Describe(e, kind, i)
    local s = string.format("%s #%d entry %d", kind == "npc" and "NPC" or "объект", i, e.entry)
    if e.tag then s = s .. " [" .. e.tag .. "]" end
    if kind == "npc" then
        if e.display then s = s .. " модель " .. e.display end
        if e.scale and e.scale ~= 1 then s = s .. " размер " .. e.scale end
        if e.emote and e.emote ~= 0 then s = s .. " анимация " .. e.emote end
    end
    return s
end

local function Selected(p, st)
    if not st.sel then Msg(p, "Ничего не выбрано: подойди к NPC/объекту и введи .scene sel") return nil end
    local list = st.sel.kind == "npc" and st.data.npcs or st.data.objects
    local e = list[st.sel.i]
    if not e then Msg(p, "Выбранное уже удалено.") return nil end
    return e, st.sel.kind, st.sel.i
end

local function AddNpc(p, st, e)
    table.insert(st.data.npcs, e)
    local i = #st.data.npcs
    local c = Scenes.SpawnNpc(p, e)
    if not c then
        table.remove(st.data.npcs, i)
        Msg(p, "Не удалось создать NPC " .. e.entry .. ". Проверь номер (например, .lookup creature таурен).")
        return nil
    end
    st.npcGuids[i] = c:GetGUID()
    st.sel = { kind = "npc", i = i }
    return i
end

local Cmd = {}

function Cmd.help(p)
    for line in ([[
.scene new <id> | edit <id> | anchor | save | stop | list
.scene npc <entry> [tag] | ring <entry> <n> <r> [анимация] | obj <entry>
.scene sel | tag <имя> | emote <n> | emoteall <n> | model <id> | scale <n> | move | face | del]]):gmatch("[^\n]+") do
        Msg(p, line)
    end
end

function Cmd.new(p, st, args, guidLow)
    local id = args[1]
    if not id or not id:match("^[%w_%-]+$") then Msg(p, "Укажи id сцены: латиница, цифры, _ и -. Пример: .scene new prologue_horde") return end
    if st then Scenes.Despawn(p, st.npcGuids); Scenes.Despawn(p, st.objGuids) end
    edit[guidLow] = { data = { id = id, map = p:GetMapId(), anchor = Pos(p), npcs = {}, objects = {} }, npcGuids = {}, objGuids = {} }
    Msg(p, "Новая сцена «" .. id .. "», карта " .. p:GetMapId() .. ". Точка персонажа = твоё место." ..
        (Scenes.Exists(id) and " Внимание: файл с таким id уже есть и будет перезаписан при .scene save." or ""))
end

function Cmd.edit(p, st, args, guidLow)
    local id = args[1]
    if not id then Msg(p, "Укажи id: .scene edit prologue_horde") return end
    local data, err = Scenes.Load(id)
    if not data then Msg(p, "Не удалось открыть «" .. id .. "»: " .. tostring(err)) return end
    if data.map ~= p:GetMapId() then Msg(p, "Сцена на карте " .. data.map .. ", а ты на " .. p:GetMapId() .. ". Перейди туда и повтори.") return end
    if st then Scenes.Despawn(p, st.npcGuids); Scenes.Despawn(p, st.objGuids) end
    st = { data = data, npcGuids = {}, objGuids = {} }
    edit[guidLow] = st
    for i in ipairs(data.npcs) do Respawn(p, st, i) end
    for i in ipairs(data.objects) do RespawnObj(p, st, i) end
    Msg(p, "Сцена «" .. id .. "» открыта: NPC " .. #data.npcs .. ", объектов " .. #data.objects .. ".")
end

function Cmd.anchor(p, st)
    st.data.anchor = Pos(p)
    Msg(p, "Точка персонажа перенесена на твоё место.")
end

function Cmd.npc(p, st, args)
    local entry = tonumber(args[1])
    if not entry then Msg(p, "Пример: .scene npc 3030 elder") return end
    local e = Pos(p); e.entry = entry; e.tag = args[2]
    local i = AddNpc(p, st, e)
    if i then Msg(p, "Добавлен " .. Describe(e, "npc", i) .. " (выбран).") end
end

function Cmd.ring(p, st, args)
    local entry, n, r, emote = tonumber(args[1]), tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
    if not (entry and n and r) then Msg(p, "Пример: .scene ring 3030 6 6 468") return end
    local a = st.data.anchor or Pos(p)
    for k = 1, n do
        local ang = a.o + (2 * math.pi) * k / (n + 1) -- оставляем место прямо перед персонажем
        local e = { entry = entry, x = a.x + math.cos(ang) * r, y = a.y + math.sin(ang) * r, z = a.z,
                    o = (ang + math.pi) % (2 * math.pi), emote = emote }
        AddNpc(p, st, e)
    end
    Msg(p, "Круг из " .. n .. " NPC " .. entry .. ", радиус " .. r .. ". Место прямо перед точкой персонажа свободно для старшего.")
end

function Cmd.obj(p, st, args)
    local entry = tonumber(args[1])
    if not entry then Msg(p, "Пример: .scene obj 181288") return end
    local e = Pos(p); e.entry = entry
    table.insert(st.data.objects, e)
    local i = #st.data.objects
    local go = Scenes.SpawnObject(p, e)
    if not go then table.remove(st.data.objects, i); Msg(p, "Не удалось создать объект " .. entry .. ".") return end
    st.objGuids[i] = go:GetGUID()
    st.sel = { kind = "obj", i = i }
    Msg(p, "Добавлен " .. Describe(e, "obj", i) .. " (выбран).")
end

function Cmd.sel(p, st)
    local best, bestD
    local px, py, pz = p:GetX(), p:GetY(), p:GetZ()
    local function check(list, kind)
        for i, e in ipairs(list) do
            local d = (e.x - px) ^ 2 + (e.y - py) ^ 2 + (e.z - pz) ^ 2
            if not bestD or d < bestD then best, bestD = { kind = kind, i = i }, d end
        end
    end
    check(st.data.npcs, "npc"); check(st.data.objects, "obj")
    if not best then Msg(p, "В сцене пока ничего нет.") return end
    st.sel = best
    local list = best.kind == "npc" and st.data.npcs or st.data.objects
    Msg(p, "Выбран " .. Describe(list[best.i], best.kind, best.i) .. string.format(", %.1f м от тебя.", math.sqrt(bestD)))
end

local function NpcSetter(field, conv, label)
    return function(p, st, args)
        local e, kind, i = Selected(p, st); if not e then return end
        if kind ~= "npc" then Msg(p, "Это работает только для NPC.") return end
        local v = conv(args[1])
        if v == nil then Msg(p, "Укажи значение: .scene " .. field .. " <...>") return end
        e[field] = v
        Respawn(p, st, i)
        Msg(p, label .. ": " .. Describe(e, "npc", i))
    end
end

Cmd.tag   = NpcSetter("tag", function(v) return v end, "Метка")
Cmd.emote = NpcSetter("emote", tonumber, "Анимация")
Cmd.model = NpcSetter("display", tonumber, "Модель")
Cmd.scale = NpcSetter("scale", tonumber, "Размер")

function Cmd.emoteall(p, st, args)
    local v = tonumber(args[1])
    if not v then Msg(p, "Пример: .scene emoteall 468") return end
    for i, e in ipairs(st.data.npcs) do e.emote = v; Respawn(p, st, i) end
    Msg(p, "Анимация " .. v .. " у всех NPC сцены (" .. #st.data.npcs .. ").")
end

function Cmd.move(p, st)
    local e, kind, i = Selected(p, st); if not e then return end
    e.x, e.y, e.z, e.o = p:GetX(), p:GetY(), p:GetZ(), p:GetO()
    if kind == "npc" then Respawn(p, st, i) else RespawnObj(p, st, i) end
    Msg(p, "Перенесено: " .. Describe(e, kind, i))
end

function Cmd.face(p, st)
    local e, kind, i = Selected(p, st); if not e then return end
    e.o = math.atan2(p:GetY() - e.y, p:GetX() - e.x) % (2 * math.pi)
    if kind == "npc" then Respawn(p, st, i) else RespawnObj(p, st, i) end
    Msg(p, "Развёрнуто к тебе: " .. Describe(e, kind, i))
end

function Cmd.del(p, st)
    local e, kind, i = Selected(p, st); if not e then return end
    if kind == "npc" then
        Scenes.Despawn(p, { st.npcGuids[i] }); table.remove(st.data.npcs, i); table.remove(st.npcGuids, i)
    else
        Scenes.Despawn(p, { st.objGuids[i] }); table.remove(st.data.objects, i); table.remove(st.objGuids, i)
    end
    st.sel = nil
    Msg(p, "Удалено: " .. Describe(e, kind, i))
end

function Cmd.list(p, st)
    local d = st.data
    Msg(p, "Сцена «" .. d.id .. "», карта " .. d.map .. ": NPC " .. #d.npcs .. ", объектов " .. #d.objects .. ".")
    for i, e in ipairs(d.npcs) do Msg(p, "  " .. Describe(e, "npc", i)) end
    for i, e in ipairs(d.objects) do Msg(p, "  " .. Describe(e, "obj", i)) end
end

function Cmd.save(p, st)
    local ok, err = Scenes.Save(st.data)
    if ok then Msg(p, "Сохранено: scenes/" .. st.data.id .. ".scene")
    else Msg(p, "Ошибка сохранения: " .. tostring(err)) end
end

function Cmd.stop(p, st, _, guidLow)
    Scenes.Despawn(p, st.npcGuids); Scenes.Despawn(p, st.objGuids)
    edit[guidLow] = nil
    Msg(p, "Редактирование закрыто, расставленное убрано.")
end

local NEEDS_SCENE = { anchor = 1, npc = 1, ring = 1, emoteall = 1, obj = 1, sel = 1, tag = 1, emote = 1, model = 1,
                      scale = 1, move = 1, face = 1, del = 1, list = 1, save = 1, stop = 1 }

local function OnCommand(_, player, command)
    if not player or not command then return end
    local words = {}
    for w in command:gsub("^%s*%.?", ""):gmatch("%S+") do table.insert(words, w) end
    if not words[1] or words[1]:lower() ~= "scene" then return end
    if player:GetGMRank() < 1 then return end
    Scenes = Scenes or (Chronicles and Chronicles.Scenes)
    if not Scenes then Msg(player, "Модуль сцен не загружен (core/scenes.lua).") return false end

    local sub = (words[2] or "help"):lower()
    local args = { select(3, unpack(words)) }
    local fn = Cmd[sub]
    if not fn then Msg(player, "Нет такой команды. .scene help") return false end

    local guidLow = player:GetGUIDLow()
    local st = edit[guidLow]
    if NEEDS_SCENE[sub] and not st then Msg(player, "Сначала .scene new <id> или .scene edit <id>") return false end
    if st and st.data.map ~= player:GetMapId() and sub ~= "new" and sub ~= "edit" and sub ~= "stop" then
        Msg(player, "Сцена на карте " .. st.data.map .. ", а ты на " .. player:GetMapId() .. ".") return false
    end
    fn(player, st, args, guidLow)
    return false
end

RegisterPlayerEvent(EV_COMMAND, OnCommand)
print("[Chronicles] scene_editor.lua loaded")
