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
  .scene name <Имя> [; подпись]   имя (и подпись) выбранного NPC — нужен sql/world/04_npc_slots.sql
  .scene cast <spell> [soul|self] [каждые N сек]   каст выбранного NPC; .scene cast 0 — убрать
  .scene ai <роль|off>            выбранный NPC «живой» (отвечает в /с через Claude), роли: .ai list
  .scene move                     перенести выбранное на твоё место
  .scene face                     развернуть выбранное лицом к тебе
  .scene del                      удалить выбранное
  .scene list                     что есть в сцене
  .scene save                     сохранить в файл
  .scene stop                     убрать расставленное (несохранённое пропадёт)
  .scene clear [радиус]           убрать ВСЕ временные NPC вокруг (не из базы), по умолчанию 60 м

  Управление сценами:
  .scene ls                       список сохранённых сцен
  .scene goto <id>                телепорт к точке души сцены
  .scene moveto                   перенести открытую сцену целиком сюда (точка души = ты, поворот = твой взгляд)
  .scene moveto <id>              то же для сохранённой сцены, можно с другой карты
  .scene saveas <новый id>        сохранить открытую сцену под новым именем
  .scene copy <id> <новый id>     копия файла сцены
  .scene remove <id>              удалить файл сцены
  .scene play <id>                показать сцену на 60 секунд (без редактирования)

  Телепорт:
  .scene telelist [фильтр]        точки телепорта сервера (game_tele) для вкладки «Телепорт»
  .scene where                    твои координаты (для копирования из окна билдера)
  .scene saytest [текст]          выделенный NPC говорит обычной речью NPC (жёлтой); + его данные
  .scene say <текст>              выделенный NPC говорит с облачком (как в прологе и у ИИ-NPC)
  .scene bubble                   диагностика облачков: 9 вариантов речи по очереди (каждые 4 с)

  Поведение выбранного NPC:
  .scene act stand|wander [радиус]|patrol|walk|follow|attack <метка>
                                  стоит / бродит / патруль по точкам по кругу / идёт по точкам один раз /
                                  идёт за тобой / нападает на NPC сцены с меткой
  .scene wp add|undo|clear|list   точки пути: add — точка на твоём месте (первая включает патруль)
  .scene run on|off               бегом или шагом
  .scene faction <n>              сторона: 35 дружелюбный, 14 враждебный, 11 Штормград, 29 Оргриммар
  .scene react passive|defensive|aggressive  не отвечает / отвечает на удар / нападает сам
  .scene hostile | friendly       быстро: враг игроков (14 + aggressive) / мирный (35 + passive)

  Для аддона-билдера (ChroniclesEditor):
  .scene dump                     состояние сцены служебными строками [SCN]...
  .scene pick <npc|obj> <номер>   выбрать элемент по номеру
  .scene nudge <f|b|l|r|u|d|rot> <шаг>  сдвинуть выбранное относительно твоего взгляда
                                  (метры; для rot — градусы, плюс = против часовой)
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
    if e.name then s = s .. " «" .. e.name .. "»" end
    if e.tag then s = s .. " [" .. e.tag .. "]" end
    if kind == "npc" then
        if e.ai then s = s .. " ИИ:" .. e.ai end
        if e.equip then s = s .. " оружие " .. (e.equip[1] or 0) .. "/" .. (e.equip[2] or 0) .. "/" .. (e.equip[3] or 0) end
        if e.auras then s = s .. " ауры " .. table.concat(e.auras, ",") end
        if e.cast then s = s .. " каст " .. e.cast .. " → " .. (e.castTarget == "self" and "себя" or "душу") ..
            ((e.castEvery or 0) > 0 and (" каждые " .. e.castEvery .. " с") or "") end
        if e.display then s = s .. " модель " .. e.display end
        if e.scale and e.scale ~= 1 then s = s .. " размер " .. e.scale end
        if e.emote and e.emote ~= 0 then s = s .. " анимация " .. e.emote end
        if e.act and e.act ~= "stand" then
            s = s .. " поведение " .. e.act .. (e.act == "attack" and (" " .. tostring(e.target)) or "") ..
                ((e.act == "wander" and e.radius) and (" r" .. e.radius) or "") ..
                ((e.path and #e.path > 0) and (", точек пути " .. #e.path) or "") .. (e.run and ", бегом" or "")
        end
        if e.faction then s = s .. " сторона " .. e.faction end
        if e.react then s = s .. " " .. e.react end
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
    for line in ([==[
.scene new <id> | edit <id> | anchor | save | stop | list
.scene npc <entry> [tag] | ring <entry> <n> <r> [анимация] | obj <entry>
.scene sel | tag <имя> | emote <n> | emoteall <n> | model <id> | scale <n> | move | face | del
.scene name <Имя> [; подпись] | cast <spell> [soul|self] [каждые N с]
.scene equip main|off|ranged <предмет> | aura <spell> | show <spell>
.scene act stand|wander|patrol|walk|follow|attack <метка> | wp add|undo|clear|list | run on|off
.scene faction <n> | react passive|defensive|aggressive | hostile | friendly
.scene ls | goto <id> | moveto [id] | saveas <id> | copy <id> <новый> | remove <id> | play <id>]==]):gmatch("[^\n]+") do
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

-- Поведение
local ACTS = { stand = "стоит", wander = "бродит", patrol = "патрулирует", walk = "идёт по пути", follow = "идёт за игроком", attack = "нападает" }

local function SelNpc(p, st)
    local e, kind, i = Selected(p, st); if not e then return end
    if kind ~= "npc" then Msg(p, "Это работает только для NPC.") return end
    return e, i
end

function Cmd.act(p, st, args)
    local e, i = SelNpc(p, st); if not e then return end
    local a = (args[1] or ""):lower()
    if not ACTS[a] then Msg(p, "Пример: .scene act patrol (stand, wander [r], patrol, walk, follow, attack <метка>)") return end
    if a == "attack" then
        if not args[2] then Msg(p, "Кого атаковать? .scene act attack <метка NPC сцены>") return end
        e.target = args[2]
        e.react = e.react or "aggressive"
    else
        e.target = nil
    end
    e.radius = (a == "wander") and (tonumber(args[2]) or e.radius or 8) or nil
    e.act = (a ~= "stand") and a or nil
    if (a == "patrol" or a == "walk") and not (e.path and #e.path > 0) then
        Msg(p, "Нет точек пути: встань туда, куда идти, и .scene wp add (несколько раз).")
    end
    Respawn(p, st, i)
    Msg(p, "Поведение: " .. ACTS[a] .. ". " .. Describe(e, "npc", i))
end

function Cmd.wp(p, st, args)
    local e, i = SelNpc(p, st); if not e then return end
    local sub = (args[1] or "add"):lower()
    e.path = e.path or {}
    if sub == "add" then
        table.insert(e.path, { x = p:GetX(), y = p:GetY(), z = p:GetZ() })
        if not e.act or e.act == "stand" then e.act = "patrol" end
        Msg(p, "Точка пути " .. #e.path .. " поставлена. Добавь ещё (.scene wp add) — NPC ходит между ними.")
    elseif sub == "undo" then
        table.remove(e.path)
        Msg(p, "Последняя точка убрана, осталось " .. #e.path .. ".")
    elseif sub == "clear" then
        e.path = nil
        if e.act == "patrol" or e.act == "walk" then e.act = nil end
        Msg(p, "Путь очищен, NPC стоит.")
    elseif sub == "list" then
        for n, w in ipairs(e.path) do
            Msg(p, string.format("  %d: %.1f %.1f %.1f  (%.1f м от тебя)", n, w.x, w.y, w.z,
                math.sqrt((w.x - p:GetX()) ^ 2 + (w.y - p:GetY()) ^ 2)))
        end
        if #e.path == 0 then Msg(p, "Точек пути нет.") end
        return
    else
        Msg(p, "Пример: .scene wp add | undo | clear | list") return
    end
    if #e.path == 0 then e.path = nil end
    Respawn(p, st, i)
end

function Cmd.run(p, st, args)
    local e, i = SelNpc(p, st); if not e then return end
    local v = (args[1] or "on"):lower()
    e.run = (v == "on" or v == "1" or v == "да") or nil
    Respawn(p, st, i)
    Msg(p, e.run and "Бегает." or "Ходит шагом.")
end

function Cmd.faction(p, st, args)
    local e, i = SelNpc(p, st); if not e then return end
    local v = tonumber(args[1])
    if not v then Msg(p, "Пример: .scene faction 14 (35 дружелюбный, 14 враждебный, 11 Штормград, 29 Оргриммар)") return end
    e.faction = (v ~= 35) and v or nil
    Respawn(p, st, i)
    Msg(p, "Сторона " .. v .. ".")
end

function Cmd.react(p, st, args)
    local e, i = SelNpc(p, st); if not e then return end
    local v = (args[1] or ""):lower()
    if not Scenes.REACT[v] then Msg(p, "Пример: .scene react aggressive (passive, defensive, aggressive)") return end
    e.react = (v ~= "passive") and v or nil
    Respawn(p, st, i)
    Msg(p, "Реакция: " .. v .. ".")
end

function Cmd.hostile(p, st)
    local e, i = SelNpc(p, st); if not e then return end
    e.faction, e.react = 14, "aggressive"
    Respawn(p, st, i)
    Msg(p, "Враждебный: нападает на игроков рядом (проверяй с .gm off).")
end

function Cmd.friendly(p, st)
    local e, i = SelNpc(p, st); if not e then return end
    e.faction, e.react = nil, nil
    if e.act == "attack" then e.act, e.target = nil, nil end
    Respawn(p, st, i)
    Msg(p, "Мирный.")
end

local SLOT_FIRST, SLOT_LAST = 9101001, 9101999

local function SqlStr(v) return "'" .. tostring(v):gsub("\\", "\\\\"):gsub("'", "''") .. "'" end

function Cmd.name(p, st, args)
    local e, kind, i = Selected(p, st); if not e then return end
    if kind ~= "npc" then Msg(p, "Имя можно дать только NPC.") return end
    local full = table.concat(args, " ")
    local name, sub = full:match("^(.-)%s*;%s*(.*)$")
    if not name then name, sub = full, "" end
    if name == "" then Msg(p, "Пример: .scene name Старейшина Тахо ; Призывающий души") return end

    -- Свободный шаблон из запаса (клиент кэширует имена, поэтому каждое переименование — новый шаблон)
    local q = WorldDBQuery("SELECT IFNULL(MIN(t.entry), 0) FROM creature_template t " ..
        "LEFT JOIN chronicle_npc_slot s ON s.entry = t.entry " ..
        "WHERE t.entry BETWEEN " .. SLOT_FIRST .. " AND " .. SLOT_LAST .. " AND s.entry IS NULL")
    local slot = q and q:GetUInt32(0) or 0
    if slot == 0 then
        Msg(p, "Нет свободных шаблонов: примените sql/world/04_npc_slots.sql и перезапустите worldserver.")
        return
    end
    if not e.display then
        local c = Unit(p, st.npcGuids[i])
        if c then e.display = c:GetDisplayId() end -- сохранить текущий облик
    end
    WorldDBExecute("INSERT INTO chronicle_npc_slot (entry, name, subname) VALUES (" .. slot .. ", " .. SqlStr(name) .. ", " .. SqlStr(sub) .. ")")
    WorldDBExecute("UPDATE creature_template SET name = " .. SqlStr(name) .. ", subname = " .. SqlStr(sub) .. " WHERE entry = " .. slot)
    Msg(p, "Переименовываю в «" .. name .. "»…")

    p:RegisterEvent(function() RunCommand("reload creature_template " .. slot) end, 1000, 1)
    p:RegisterEvent(function(_, _, _, pl)
        local s2 = edit[pl:GetGUIDLow()]
        if not s2 or s2.data.npcs[i] ~= e then return end -- сцену успели поменять
        e.entry, e.name, e.subname = slot, name, (sub ~= "" and sub or nil)
        Respawn(pl, s2, i)
        Msg(pl, "Готово: " .. Describe(e, "npc", i))
        Cmd.dump(pl, s2)
    end, 2500, 1)
end

function Cmd.cast(p, st, args)
    local e, kind, i = Selected(p, st); if not e then return end
    if kind ~= "npc" then Msg(p, "Касты только у NPC.") return end
    local spell = tonumber(args[1])
    if not spell then Msg(p, "Пример: .scene cast 24173 soul 10  (soul — на душу, self — на себя, 10 — повтор каждые 10 с)") return end
    if spell == 0 then
        e.cast, e.castTarget, e.castEvery = nil, nil, nil
        Respawn(p, st, i)
        Msg(p, "Каст убран: " .. Describe(e, "npc", i))
        return
    end
    local target = (args[2] == "self") and "self" or "soul"
    e.cast, e.castTarget, e.castEvery = spell, target, tonumber(args[3]) or 0
    Respawn(p, st, i) -- при пересоздании NPC сразу кастует (на тебя — как на душу)
    Msg(p, "Каст: " .. Describe(e, "npc", i))
end

-- Оружие выбранного NPC: .scene equip main|off|ranged <предмет> (0 — убрать)
local EQUIP_SLOT = { main = 1, off = 2, ranged = 3 }
function Cmd.equip(p, st, args)
    local e, kind, i = Selected(p, st); if not e then return end
    if kind ~= "npc" then Msg(p, "Оружие только у NPC.") return end
    local slot, item = EQUIP_SLOT[(args[1] or ""):lower()], tonumber(args[2])
    if not slot or not item then Msg(p, "Пример: .scene equip main 1899  (main — правая рука, off — левая, ranged — дальний бой; 0 — убрать)") return end
    e.equip = e.equip or { 0, 0, 0 }
    e.equip[slot] = item
    Respawn(p, st, i)
    Msg(p, "Оружие: " .. Describe(e, "npc", i))
end

-- Постоянная аура выбранного NPC: .scene aura <spell> — добавить или убрать (повторный вызов); .scene aura 0 — убрать все
function Cmd.aura(p, st, args)
    local e, kind, i = Selected(p, st); if not e then return end
    if kind ~= "npc" then Msg(p, "Ауры только у NPC.") return end
    local spell = tonumber(args[1])
    if not spell then Msg(p, "Пример: .scene aura 31309  (ещё раз — убрать; 0 — убрать все)") return end
    e.auras = e.auras or {}
    if spell == 0 then e.auras = nil
    else
        local found
        for k, a in ipairs(e.auras) do if a == spell then found = k end end
        if found then table.remove(e.auras, found) else table.insert(e.auras, spell) end
        if #e.auras == 0 then e.auras = nil end
    end
    Respawn(p, st, i)
    Msg(p, "Ауры: " .. Describe(e, "npc", i))
end

-- Показать заклинание: выбранный NPC сцены кастует один раз на себя (в сцену не сохраняется)
function Cmd.show(p, st, args)
    local e, kind, i = Selected(p, st); if not e then return end
    local spell = tonumber(args[1])
    if kind ~= "npc" or not spell then Msg(p, "Пример: .scene show 24173  (выбранный NPC кастует один раз)") return end
    local c = Unit(p, st.npcGuids[i])
    if c then c:CastSpell(c, spell, true) end
end

function Cmd.ls(p)
    local ids = Scenes.List()
    for _, id in ipairs(ids) do
        local d = Scenes.Load(id)
        p:SendBroadcastMessage("[SCN]" .. table.concat({ "file", id, d and d.map or "?", d and #d.npcs or 0, d and #d.objects or 0 }, "~"))
    end
    p:SendBroadcastMessage("[SCN]files~" .. #ids)
    Msg(p, #ids == 0 and "Сохранённых сцен нет." or ("Сцен: " .. #ids .. " — " .. table.concat(ids, ", ")))
end

Cmd["goto"] = function(p, _, args)
    local d, err = Scenes.Load(args[1] or "")
    if not d then Msg(p, "Не открыть «" .. tostring(args[1]) .. "»: " .. tostring(err)) return end
    local a = d.anchor or (d.npcs[1] and { x = d.npcs[1].x, y = d.npcs[1].y, z = d.npcs[1].z, o = 0 })
    if not a then Msg(p, "В сцене нет точки души.") return end
    p:Teleport(d.map, a.x, a.y, a.z + 0.5, a.o or 0)
    Msg(p, "Телепорт к сцене «" .. d.id .. "».")
end

function Cmd.moveto(p, st, args, guidLow)
    if args and args[1] then
        -- .scene moveto <id>: открыть сцену без расстановки (можно с другой карты) и перенести сюда
        local data, err = Scenes.Load(args[1])
        if not data then Msg(p, "Не открыть «" .. args[1] .. "»: " .. tostring(err)) return end
        if st then Scenes.Despawn(p, st.npcGuids); Scenes.Despawn(p, st.objGuids) end
        st = { data = data, npcGuids = {}, objGuids = {} }
        edit[guidLow] = st
    end
    if not st then Msg(p, "Сначала открой сцену или укажи id: .scene moveto prologue_horde") return end
    local d = st.data
    local a = d.anchor or Pos(p)
    local nx, ny, nz, no = p:GetX(), p:GetY(), p:GetZ(), p:GetO()
    local dth = no - (a.o or 0)
    local cs, sn = math.cos(dth), math.sin(dth)
    local function move(e)
        local rx, ry = e.x - a.x, e.y - a.y
        e.x, e.y = nx + rx * cs - ry * sn, ny + rx * sn + ry * cs
        e.z = nz + (e.z - a.z)
        e.o = ((e.o or 0) + dth) % (2 * math.pi)
    end
    for _, e in ipairs(d.npcs) do move(e) end
    for _, e in ipairs(d.objects) do move(e) end
    d.anchor = { x = nx, y = ny, z = nz, o = no }
    d.map = p:GetMapId()
    for i in ipairs(d.npcs) do Respawn(p, st, i) end
    for i in ipairs(d.objects) do RespawnObj(p, st, i) end
    Msg(p, "Сцена перенесена сюда и развёрнута по твоему взгляду. Не забудь «Сохранить».")
end

function Cmd.copy(p, _, args)
    local from, to = args[1], args[2]
    if not (from and to and to:match("^[%w_%-]+$")) then Msg(p, "Пример: .scene copy prologue_horde prologue_alliance") return end
    local d, err = Scenes.Load(from)
    if not d then Msg(p, "Не открыть «" .. from .. "»: " .. tostring(err)) return end
    if Scenes.Exists(to) then Msg(p, "Сцена «" .. to .. "» уже есть, выбери другое имя.") return end
    d.id = to
    local ok, e2 = Scenes.Save(d)
    Msg(p, ok and ("Скопировано: «" .. from .. "» → «" .. to .. "».") or ("Ошибка: " .. tostring(e2)))
    Cmd.ls(p)
end

function Cmd.saveas(p, st, args)
    local id = args[1]
    if not id or not id:match("^[%w_%-]+$") then Msg(p, "Пример: .scene saveas prologue_alliance") return end
    st.data.id = id
    Cmd.save(p, st)
end

function Cmd.remove(p, _, args)
    local id = args[1]
    if not id or not Scenes.Exists(id) then Msg(p, "Нет сцены «" .. tostring(id) .. "».") return end
    Scenes.Remove(id)
    Msg(p, "Сцена «" .. id .. "» удалена.")
    Cmd.ls(p)
end

function Cmd.play(p, _, args)
    local d, err = Scenes.Load(args[1] or "")
    if not d then Msg(p, "Не открыть «" .. tostring(args[1]) .. "»: " .. tostring(err)) return end
    if d.map ~= p:GetMapId() then Msg(p, "Сцена на карте " .. d.map .. ". Сначала «Телепорт к сцене».") return end
    local n = 0
    Scenes.Spawn(p, d, nil, function(c)
        n = n + 1
        c:RegisterEvent(function(_, _, _, cr) if cr then cr:DespawnOrUnsummon(0) end end, 60000, 1)
    end)
    Msg(p, "Показ сцены «" .. d.id .. "» на 60 секунд: NPC " .. n .. ".")
end

function Cmd.say(p, _, args)
    local t = p:GetSelection()
    local c = t and t:ToCreature()
    if not c then Msg(p, "Выдели NPC и повтори: .scene say Текст") return end
    local text = table.concat(args, " ")
    if text == "" then Msg(p, "Пример: .scene say Добро пожаловать, душа!") return end
    Scenes.SayBubble(c, text, c:GetName())
end

function Cmd.saytest(p, _, args)
    local t = p:GetSelection()
    local c = t and t:ToCreature()
    if not c then Msg(p, "Выдели NPC и повтори .scene saytest") return end
    Msg(p, string.format("entry %d, guid %d, из базы: %s, фракция %d, unit_flags %d, npc_flags %d",
        c:GetEntry(), c:GetGUIDLow(), tostring(c:GetDBTableGUIDLow()), c:GetFaction(), c:GetUnitFlags(), c:GetNPCFlags()))
    Msg(p, "хозяин: " .. tostring(c:GetOwnerGUID()) .. ", создатель: " .. tostring(c:GetCreatorGUID()))
    local text = table.concat(args, " ")
    if text == "" then text = "Проверка облачка (скрипт)" end
    c:SendUnitSay(text, 0)
end

-- Диагностика облачков: шлём ТОЛЬКО себе разные варианты SMSG_MESSAGECHAT и смотрим, над чем появится облачко.
local BUBBLE_GAP = 4000
local function ChatPkt(chatType, lang, sender, senderName, receiver, text)
    local pkt = CreatePacket(0x096, 64 + #senderName + #text)
    pkt:WriteUByte(chatType)
    pkt:WriteULong(lang)
    pkt:WriteGUID(sender)
    pkt:WriteULong(0)
    if chatType >= 0x0C and chatType <= 0x10 then -- MONSTER_SAY/PARTY/YELL/WHISPER/EMOTE
        pkt:WriteULong(#senderName + 1)
        pkt:WriteString(senderName)
    end
    pkt:WriteGUID(receiver or 0)
    pkt:WriteULong(#text + 1)
    pkt:WriteString(text)
    pkt:WriteUByte(0)
    return pkt
end

function Cmd.bubble(p)
    local t = p:GetSelection()
    local c = t and t:ToCreature()
    if not c then Msg(p, "Выдели NPC рядом (5–10 м, в кадре) и повтори .scene bubble") return end
    local cg, cn = c:GetGUID(), c:GetName() or "NPC"
    local pg, pn = p:GetGUID(), p:GetName()
    local myLang = (p:GetTeam() == 1) and 1 or 7 -- орочий / всеобщий (как у /с)
    local SAY, MSAY, MPARTY, MYELL = 0x01, 0x0C, 0x0D, 0x0E
    local tests = {
        { "ты: SAY (контроль)",                  function() return ChatPkt(SAY,   0, pg, "", pg, "1 — облачко над тобой?") end },
        { "ты: MONSTER_SAY",                     function() return ChatPkt(MSAY,  0, pg, pn, 0,  "2 — облачко над тобой?") end },
        { "NPC: MONSTER_SAY, язык 0",            function() return ChatPkt(MSAY,  0, cg, cn, 0,  "3 — облачко над NPC?") end },
        { "NPC: MONSTER_SAY, адресат = ты",      function() return ChatPkt(MSAY,  0, cg, cn, pg, "4 — облачко над NPC?") end },
        { "NPC: MONSTER_SAY, язык фракции",      function() return ChatPkt(MSAY, myLang, cg, cn, 0, "5 — облачко над NPC?") end },
        { "NPC: MONSTER_YELL",                   function() return ChatPkt(MYELL, 0, cg, cn, 0,  "6 — облачко над NPC?") end },
        { "NPC: SAY как игрок",                  function() return ChatPkt(SAY,   0, cg, "", cg, "7 — облачко над NPC?") end },
        { "NPC: MONSTER_PARTY",                  function() return ChatPkt(MPARTY,0, cg, cn, 0,  "8 — облачко над NPC?") end },
    }
    Msg(p, "Смотри на NPC и на себя. Запиши номера, у которых БЫЛО облачко. Всего 9, каждые 4 с.")
    for i, tst in ipairs(tests) do
        p:RegisterEvent(function(_, _, _, pl)
            if not pl then return end
            Msg(pl, i .. ") " .. tst[1])
            pl:SendPacket(tst[2](), true)
        end, BUBBLE_GAP * i, 1)
    end
    p:RegisterEvent(function(_, _, _, pl)
        if not pl then return end
        local cr = pl:GetMap():GetWorldObject(cg)
        Msg(pl, "9) NPC: штатная речь ядра (Say)")
        if cr then cr:ToCreature():SendUnitSay("9 — облачко над NPC?", 0) end
        pl:RegisterEvent(function(_, _, _, p2) if p2 then Msg(p2, "Готово. Пришли номера с облачком.") end end, BUBBLE_GAP, 1)
    end, BUBBLE_GAP * (#tests + 1), 1)
end

function Cmd.clear(p, st, args, guidLow)
    local r = tonumber(args[1]) or 60
    local n = 0
    for _, c in ipairs(p:GetCreaturesInRange(r) or {}) do
        if c:GetDBTableGUIDLow() == 0 then -- временный: создан скриптом/командой, в базе его нет
            c:DespawnOrUnsummon(0)
            n = n + 1
        end
    end
    if st then st.npcGuids = {}; st.objGuids = {} end -- расставленное редактором тоже убрано
    Msg(p, "Убрано временных NPC в радиусе " .. r .. " м: " .. n .. ".")
end

function Cmd.where(p)
    local zone = p:GetZoneId()
    p:SendBroadcastMessage(string.format("[SCN]pos~%d~%.3f~%.3f~%.3f~%.3f~%d",
        p:GetMapId(), p:GetX(), p:GetY(), p:GetZ(), p:GetO(), zone or 0))
end

local MAP_NAMES = { [0] = "Вост. королевства", [1] = "Калимдор", [530] = "Запределье", [571] = "Нордскол" }

function Cmd.telelist(p, _, args)
    local filter = (args[1] or ""):gsub("[^%w_%-]", "")
    local q = WorldDBQuery("SELECT name, map FROM game_tele" ..
        (filter ~= "" and (" WHERE name LIKE '%" .. filter .. "%'") or "") .. " ORDER BY name LIMIT 300")
    local n = 0
    if q then
        repeat
            n = n + 1
            local map = q:GetUInt32(1)
            p:SendBroadcastMessage("[SCN]tele~" .. q:GetString(0) .. "~" .. map .. "~" .. (MAP_NAMES[map] or ("карта " .. map)))
        until not q:NextRow()
    end
    p:SendBroadcastMessage("[SCN]teles~" .. n)
end

function Cmd.ai(p, st, args)
    local e, kind, i = Selected(p, st); if not e then return end
    if kind ~= "npc" then Msg(p, "Только для NPC.") return end
    local id = args[1]
    if not id then Msg(p, "Пример: .scene ai elder_horde (или .scene ai off)") return end
    if id == "off" then e.ai = nil
    elseif not (Chronicles.AiPersonas and type(Chronicles.AiPersonas[id]) == "table") then
        Msg(p, "Нет роли «" .. id .. "». Список: .ai list") return
    else e.ai = id end
    Respawn(p, st, i)
    Msg(p, (e.ai and ("«Живой»: роль " .. e.ai) or "Обычный NPC") .. " — " .. Describe(e, "npc", i))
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

function Cmd.dump(p, st)
    -- Служебные строки для аддона (без цвета, разделитель ~). Аддон прячет их из чата.
    -- Не «|»: в чате WoW это служебный символ (|n — перенос строки и т. п.).
    local function out(line) p:SendBroadcastMessage("[SCN]" .. line) end
    if not st then out("none") return end
    local d = st.data
    local px, py, pz = p:GetX(), p:GetY(), p:GetZ()
    local function dist(e) return string.format("%.1f", math.sqrt((e.x - px) ^ 2 + (e.y - py) ^ 2 + (e.z - pz) ^ 2)) end
    out(table.concat({ "begin", d.id, d.map, #d.npcs, #d.objects,
        st.sel and st.sel.kind or "", st.sel and st.sel.i or 0 }, "~"))
    -- номер существа в мире: аддон выбирает NPC в списке, когда GM берёт его в цель
    local function lowOf(guid) local c = Unit(p, guid); return c and c:GetGUIDLow() or 0 end
    for i, e in ipairs(d.npcs) do
        out(table.concat({ "npc", i, e.entry, e.tag or "", e.display or "", e.scale or 1, e.emote or 0, dist(e),
            ((e.name or ""):gsub("[~|]", "/")), e.cast or 0, e.castTarget or "soul", e.castEvery or 0,
            e.act or "stand", e.path and #e.path or 0, e.run and 1 or 0, e.faction or 35, e.react or "passive",
            e.target or "", e.radius or 8, lowOf(st.npcGuids[i]) }, "~"))
    end
    for i, e in ipairs(d.objects) do
        out(table.concat({ "obj", i, e.entry, dist(e) }, "~"))
    end
    out("end")
end

function Cmd.pick(p, st, args)
    local kind, i = args[1], tonumber(args[2])
    local list = (kind == "npc" and st.data.npcs) or (kind == "obj" and st.data.objects) or nil
    if not list or not i or not list[i] then Msg(p, "Пример: .scene pick npc 3") return end
    st.sel = { kind = kind, i = i }
    Msg(p, "Выбран " .. Describe(list[i], kind, i))
end

function Cmd.nudge(p, st, args)
    local e, kind, i = Selected(p, st); if not e then return end
    local axis, step = args[1], tonumber(args[2]) or 0.5
    local o = p:GetO()
    if axis == "f" then e.x = e.x + math.cos(o) * step; e.y = e.y + math.sin(o) * step
    elseif axis == "b" then e.x = e.x - math.cos(o) * step; e.y = e.y - math.sin(o) * step
    elseif axis == "l" then e.x = e.x + math.cos(o + math.pi / 2) * step; e.y = e.y + math.sin(o + math.pi / 2) * step
    elseif axis == "r" then e.x = e.x + math.cos(o - math.pi / 2) * step; e.y = e.y + math.sin(o - math.pi / 2) * step
    elseif axis == "u" then e.z = e.z + step
    elseif axis == "d" then e.z = e.z - step
    elseif axis == "rot" then e.o = ((e.o or 0) + math.rad(step)) % (2 * math.pi)
    else Msg(p, "Ось: f b l r u d rot. Пример: .scene nudge f 0.5") return end
    if kind == "npc" then Respawn(p, st, i) else RespawnObj(p, st, i) end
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

local NEEDS_SCENE = { equip = 1, aura = 1, show = 1, anchor = 1, npc = 1, ring = 1, emoteall = 1, pick = 1, nudge = 1, name = 1, cast = 1, ai = 1, saveas = 1, obj = 1, sel = 1, tag = 1, emote = 1, model = 1,
                      scale = 1, move = 1, face = 1, del = 1, list = 1, save = 1, stop = 1,
                      act = 1, wp = 1, run = 1, faction = 1, react = 1, hostile = 1, friendly = 1 }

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
    local ext = Chronicles.SceneCmd or {} -- команды из других файлов (editor/scene_look.lua и т. п.)
    local fn = Cmd[sub] or ext[sub]
    if not fn then Msg(player, "Нет такой команды. .scene help") return false end

    local guidLow = player:GetGUIDLow()
    local st = edit[guidLow]
    if (NEEDS_SCENE[sub] or (Chronicles.SceneCmdNeeds or {})[sub]) and not st then Msg(player, "Сначала .scene new <id> или .scene edit <id>") return false end
    if st and st.data.map ~= player:GetMapId() and not ({ new = 1, edit = 1, stop = 1, dump = 1, ls = 1, ["goto"] = 1, remove = 1, play = 1, moveto = 1, copy = 1, telelist = 1, where = 1, saytest = 1, say = 1, clear = 1, bubble = 1 })[sub] then
        Msg(player, "Сцена на карте " .. st.data.map .. ", а ты на " .. player:GetMapId() .. ".") return false
    end
    fn(player, st, args, guidLow)
    return false
end

-- Для команд из других файлов редактора (Chronicles.SceneCmd[имя] = function(p, st, args, guidLow))
Chronicles = Chronicles or {}
Chronicles.SceneEdit = { edit = edit, Msg = Msg, Pos = Pos, Unit = Unit, Respawn = Respawn, AddNpc = AddNpc,
    SelNpc = SelNpc, Describe = Describe, Dump = function(p, st) Cmd.dump(p, st) end }

-- Ошибка в команде не должна превращаться в «команда не существует» от ядра: показать её GM
RegisterPlayerEvent(EV_COMMAND, function(e, player, command, ...)
    local ok, res = pcall(OnCommand, e, player, command, ...)
    if ok then return res end
    print("[Chronicles] ошибка команды «" .. tostring(command) .. "»: " .. tostring(res))
    if player then player:SendBroadcastMessage("|cffff4040[Ошибка]|r ." .. tostring(command) .. ": " .. tostring(res)) end
    return false
end)
print("[Chronicles] scene_editor.lua loaded")
