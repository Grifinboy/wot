--[[
  Хроники Азерота — редактор сцен: NPC с видом персонажа (раса, пол, лицо, причёска, одежда).
  Работает поверх core/outfits.lua (приём «зеркального изображения», без патча клиента).
  Команды добавляются к .scene (только GM, нужна открытая сцена):

    .scene human <раса> <пол> [сторона]   новый NPC-персонаж на твоём месте (выбран)
                                          раса: 1 человек, 2 орк, 3 дворф, 4 ночной эльф, 5 нежить,
                                          6 таурен, 7 гном, 8 тролль, 10 эльф крови, 11 дреней; пол 0/1
    .scene look                           вид выбранного NPC служебной строкой [SCN]look~… (для аддона)
    .scene look race|gender|skin|face|hair|haircolor|beard <n>   поменять одну черту
    .scene look off                       убрать вид персонажа (вернуть модель шаблона)
    .scene wear <предмет>                 надеть: слот по типу предмета; оружие — в руки (как .scene equip)
    .scene wear clear <слот|all>          снять: head shoulder shirt chest waist legs feet wrist hands back tabard
                                          main off ranged, all — всё
    .scene copyme                         внешность и надетые вещи (с оружием) — как у тебя

  Внешность NPC клиент читает при появлении, поэтому каждая правка пересоздаёт NPC (это быстро).
]]
Chronicles = Chronicles or {}
Chronicles.SceneCmd = Chronicles.SceneCmd or {}
Chronicles.SceneCmdNeeds = Chronicles.SceneCmdNeeds or {}
local C, NEEDS = Chronicles.SceneCmd, Chronicles.SceneCmdNeeds

-- Настройки
local BASE_ENTRY = 9101999  -- шаблон для новых NPC-персонажей (последний из запаса имён; имя даст .scene name)
local FACTION_BY_SIDE = { horde = 29, alliance = 11 }
local FEATURES = { race = "race", gender = "gender", skin = "skin", face = "face", hair = "hair",
                   haircolor = "hairColor", beard = "beard" }
local WEAPON_KEYS = { main = 1, off = 2, ranged = 3 }

local function E() return Chronicles.SceneEdit end
local function O() return Chronicles.Outfits end

local function Ready(p)
    if not (E() and O()) then
        p:SendBroadcastMessage("|cffff4040[Сцена]|r Нет модуля внешности: проверь, что загружены core/outfits.lua и editor/scene_editor.lua (reload ale).")
        return false
    end
    return true
end

-- Служебная строка для аддона: look~i~раса~пол~кожа~лицо~волосы~цвет~борода~11 предметов через ,~3 оружия через ,~сторона~имя
local function SendLook(p, st)
    local function out(line) p:SendBroadcastMessage("[SCN]" .. line) end
    local sel = st and st.sel
    local e = sel and sel.kind == "npc" and st.data.npcs[sel.i]
    if not e then out("look~none") return end
    local L = e.look
    if not L then out(table.concat({ "look", sel.i, 0 }, "~")) return end
    local items = {}
    for k = 1, #O().SLOTS do items[k] = tonumber(L.items and L.items[k]) or 0 end
    local eq = e.equip or { 0, 0, 0 }
    out(table.concat({ "look", sel.i, L.race, L.gender or 0, L.skin or 0, L.face or 0, L.hair or 0, L.hairColor or 0,
        L.beard or 0, table.concat(items, ","), (eq[1] or 0) .. "," .. (eq[2] or 0) .. "," .. (eq[3] or 0),
        e.faction or 35, ((e.name or ""):gsub("[~|]", "/")) }, "~"))
end

local function After(p, st, i, text)
    E().Respawn(p, st, i)
    if text then E().Msg(p, text) end
    SendLook(p, st)
    E().Dump(p, st)
end

function C.human(p, st, args)
    if not Ready(p) then return end
    local race, gender = tonumber(args[1]), tonumber(args[2]) or 0
    local r = race and O().RACES[race]
    if not r or (gender ~= 0 and gender ~= 1) then
        E().Msg(p, "Пример: .scene human 2 0 (раса: 1 человек, 2 орк, 3 дворф, 4 ночной эльф, 5 нежить, 6 таурен, 7 гном, 8 тролль, 10 эльф крови, 11 дреней; пол 0 муж, 1 жен)")
        return
    end
    local e = E().Pos(p)
    e.entry = BASE_ENTRY
    e.look = O().New(race, gender)
    e.faction = tonumber(args[3]) or FACTION_BY_SIDE[r.side]
    local i = E().AddNpc(p, st, e)
    if not i then return end
    E().Msg(p, "Новый NPC: " .. r.name .. (gender == 1 and ", женщина" or ", мужчина") .. ". Дальше: .scene look …, .scene wear <предмет>, .scene name <Имя>.")
    SendLook(p, st)
    E().Dump(p, st)
end

function C.look(p, st, args)
    if not Ready(p) then return end
    local what = (args[1] or ""):lower()
    if what == "" then SendLook(p, st) return end
    local e, i = E().SelNpc(p, st); if not e then return end
    if what == "off" then
        e.look = nil
        After(p, st, i, "Вид персонажа убран: " .. E().Describe(e, "npc", i))
        return
    end
    local field, v = FEATURES[what], tonumber(args[2])
    if not field or not v or v < 0 or v > 255 then
        E().Msg(p, "Пример: .scene look hair 3 (race, gender, skin, face, hair, haircolor, beard), .scene look off")
        return
    end
    if not e.look then
        E().Msg(p, "У этого NPC нет вида персонажа. Создай его через .scene human или .scene copyme.")
        return
    end
    if field == "race" and not O().RACES[v] then E().Msg(p, "Нет расы " .. v .. ". Расы: 1–8, 10, 11.") return end
    if field == "gender" and v > 1 then E().Msg(p, "Пол: 0 — мужской, 1 — женский.") return end
    e.look[field] = v
    After(p, st, i)
end

function C.wear(p, st, args)
    if not Ready(p) then return end
    local e, i = E().SelNpc(p, st); if not e then return end
    if (args[1] or ""):lower() == "clear" then
        local key = (args[2] or ""):lower()
        if key == "all" then
            if e.look then e.look.items = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 } end
            e.equip = nil
        elseif WEAPON_KEYS[key] then
            if e.equip then e.equip[WEAPON_KEYS[key]] = 0 end
        elseif O().SLOT_BY_KEY[key] and e.look then
            e.look.items[O().SLOT_BY_KEY[key]] = 0
        else
            E().Msg(p, "Пример: .scene wear clear chest (head shoulder shirt chest waist legs feet wrist hands back tabard main off ranged all)")
            return
        end
        After(p, st, i)
        return
    end
    local item = tonumber(args[1])
    local t = item and GetItemTemplate(item)
    if not t then E().Msg(p, "Нет такого предмета. Найти номер: /arm или .lookup item <название>") return end
    local inv = t:GetInventoryType()
    local w = O().WEAPON_BY_INV[inv]
    if w then
        e.equip = e.equip or { 0, 0, 0 }
        e.equip[w] = item
        After(p, st, i, "В руки: " .. t:GetName())
        return
    end
    local slot = O().SLOT_BY_INV[inv]
    if not slot then E().Msg(p, "Этот предмет не надевается (тип " .. inv .. ").") return end
    if not e.look then
        E().Msg(p, "Одежду видно только у NPC с видом персонажа: .scene human или .scene copyme.")
        return
    end
    e.look.items[slot] = item
    After(p, st, i, O().SLOTS[slot].name .. ": " .. t:GetName())
end

function C.copyme(p, st)
    if not Ready(p) then return end
    local e, i = E().SelNpc(p, st); if not e then return end
    local look, weapons = O().FromPlayer(p)
    e.look = look
    e.equip = (weapons[1] + weapons[2] + weapons[3] > 0) and weapons or nil
    After(p, st, i, "Вид и одежда скопированы с тебя: " .. E().Describe(e, "npc", i))
end

NEEDS.human, NEEDS.look, NEEDS.wear, NEEDS.copyme = 1, 1, 1, 1

print("[Chronicles] scene_look.lua loaded")
