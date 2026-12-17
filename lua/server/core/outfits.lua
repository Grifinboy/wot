--[[
  Хроники Азерота — внешность NPC как у персонажа: раса, пол, лицо, причёска и одежда (без патча клиента).

  Приём тот же, что у «Зеркального изображения» мага:
    1) NPC получает флаг UNIT_FLAG2_MIRROR_IMAGE и модель расы (голое тело нужного пола);
    2) клиент, увидев флаг, сам спрашивает сервер CMSG_GET_MIRRORIMAGE_DATA (0x401);
    3) мы отвечаем SMSG_MIRRORIMAGE_DATA (0x402): раса, пол, кожа, лицо, волосы, цвет, борода
       и 11 предметов одежды (номера моделей предметов). Клиент рисует NPC как персонажа.
  Оружие в руках — как раньше, через SetEquipmentSlots (поле equip сцены).

  Ограничение клиента: внешность читается, когда NPC появляется у игрока. Чтобы сменить её,
  NPC пересоздаётся (редактор сцен так и делает).

  look = {
    race = 2, gender = 0,                      -- раса (1 человек … 11 дреней), пол 0 муж / 1 жен
    skin = 0, face = 0, hair = 0, hairColor = 0, beard = 0,
    items = { голова, плечи, рубашка, грудь, пояс, ноги, ступни, запястья, кисти, плащ, гербовая накидка },
  }                                            -- items: номера предметов (item entry), 0 — пусто
]]
Chronicles = Chronicles or {}
local Outfits = {}
Chronicles.Outfits = Outfits

-- Настройки
local CMSG_GET_MIRRORIMAGE_DATA = 0x401
local SMSG_MIRRORIMAGE_DATA     = 0x402
local PACKET_EVENT_ON_RECEIVE   = 5
local UNIT_FIELD_FLAGS_2        = 0x6 + 0x36 -- OBJECT_END + 0x36
local UNIT_FLAG2_MIRROR_IMAGE   = 0x10
local PLAYER_BYTES              = 0x6 + 0x8E + 0x5 -- UNIT_END + 5: кожа, лицо, причёска, цвет волос
local PLAYER_BYTES_2            = 0x6 + 0x8E + 0x6 -- UNIT_END + 6: борода/украшения

-- Модели рас (ChrRaces.dbc 3.3.5a): [раса] = { мужская, женская }
Outfits.RACES = {
    [1]  = { name = "Человек",   m = 49,    f = 50,    side = "alliance" },
    [2]  = { name = "Орк",       m = 51,    f = 52,    side = "horde" },
    [3]  = { name = "Дворф",     m = 53,    f = 54,    side = "alliance" },
    [4]  = { name = "Ночной эльф", m = 55,  f = 56,    side = "alliance" },
    [5]  = { name = "Нежить",    m = 57,    f = 58,    side = "horde" },
    [6]  = { name = "Таурен",    m = 59,    f = 60,    side = "horde" },
    [7]  = { name = "Гном",      m = 1563,  f = 1564,  side = "alliance" },
    [8]  = { name = "Тролль",    m = 1478,  f = 1479,  side = "horde" },
    [10] = { name = "Эльф крови", m = 15476, f = 15475, side = "horde" },
    [11] = { name = "Дреней",    m = 16125, f = 16126, side = "alliance" },
}

-- Слоты одежды в порядке пакета; ключ — короткое имя для команд, inv — InventoryType предмета
Outfits.SLOTS = {
    { key = "head",     name = "Голова",          inv = { 1 },     pslot = 0 },
    { key = "shoulder", name = "Плечи",           inv = { 3 },     pslot = 2 },
    { key = "shirt",    name = "Рубашка",         inv = { 4 },     pslot = 3 },
    { key = "chest",    name = "Грудь",           inv = { 5, 20 }, pslot = 4 },
    { key = "waist",    name = "Пояс",            inv = { 6 },     pslot = 5 },
    { key = "legs",     name = "Ноги",            inv = { 7 },     pslot = 6 },
    { key = "feet",     name = "Ступни",          inv = { 8 },     pslot = 7 },
    { key = "wrist",    name = "Запястья",        inv = { 9 },     pslot = 8 },
    { key = "hands",    name = "Кисти рук",       inv = { 10 },    pslot = 9 },
    { key = "back",     name = "Плащ",            inv = { 16 },    pslot = 14 },
    { key = "tabard",   name = "Гербовая накидка", inv = { 19 },   pslot = 18 },
}
Outfits.SLOT_BY_KEY, Outfits.SLOT_BY_INV = {}, {}
for i, s in ipairs(Outfits.SLOTS) do
    Outfits.SLOT_BY_KEY[s.key] = i
    for _, t in ipairs(s.inv) do Outfits.SLOT_BY_INV[t] = i end
end
-- Оружие (InventoryType → поле equip сцены: 1 правая, 2 левая, 3 дальний бой)
Outfits.WEAPON_BY_INV = { [13] = 1, [17] = 1, [21] = 1, [22] = 2, [14] = 2, [23] = 2, [15] = 3, [25] = 3, [26] = 3 }

local looks = {} -- [guidLow существа] = look

local function DisplayOfItem(entry)
    entry = tonumber(entry) or 0
    if entry <= 0 then return 0 end
    local t = GetItemTemplate(entry)
    return t and t:GetDisplayId() or 0
end

function Outfits.ModelOf(look)
    local r = Outfits.RACES[look.race or 0]
    if not r then return nil end
    return (look.gender == 1) and r.f or r.m
end

-- Новая внешность по умолчанию
function Outfits.New(race, gender)
    return { race = race, gender = gender, skin = 0, face = 0, hair = 0, hairColor = 0, beard = 0,
             items = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 } }
end

-- Внешность и надетое с игрока (для «Скопировать с меня»)
function Outfits.FromPlayer(p)
    local look = Outfits.New(p:GetRace(), p:GetGender())
    look.skin      = p:GetByteValue(PLAYER_BYTES, 0)
    look.face      = p:GetByteValue(PLAYER_BYTES, 1)
    look.hair      = p:GetByteValue(PLAYER_BYTES, 2)
    look.hairColor = p:GetByteValue(PLAYER_BYTES, 3)
    look.beard     = p:GetByteValue(PLAYER_BYTES_2, 0)
    for i, s in ipairs(Outfits.SLOTS) do
        local it = p:GetEquippedItemBySlot(s.pslot)
        look.items[i] = it and it:GetEntry() or 0
    end
    local weapons = {}
    for k, slot in ipairs({ 15, 16, 17 }) do
        local it = p:GetEquippedItemBySlot(slot)
        weapons[k] = it and it:GetEntry() or 0
    end
    return look, weapons
end

-- Применить к только что созданному NPC (до того, как его увидели игроки)
function Outfits.Apply(c, look)
    local model = Outfits.ModelOf(look)
    if not model then return false end
    c:SetDisplayId(model)
    c:SetNativeDisplayId(model)
    c:SetFlag(UNIT_FIELD_FLAGS_2, UNIT_FLAG2_MIRROR_IMAGE)
    looks[c:GetGUIDLow()] = look
    return true
end

function Outfits.Forget(guidLow) looks[guidLow] = nil end

-- Клиент спрашивает внешность NPC с флагом зеркала
local function OnMirrorRequest(_, packet, player)
    if not player then return end
    local guid = packet:ReadGUID()
    local obj = player:GetMap():GetWorldObject(guid)
    local c = obj and obj:ToCreature()
    if not c then return end
    local look = looks[c:GetGUIDLow()]
    if not look then return end -- не наш: пусть ядро ответит само (копии мага)
    local out = CreatePacket(SMSG_MIRRORIMAGE_DATA, 68)
    out:WriteGUID(guid)
    out:WriteULong(Outfits.ModelOf(look) or c:GetDisplayId())
    out:WriteUByte(look.race or 1)
    out:WriteUByte(look.gender or 0)
    out:WriteUByte(1) -- класс: на вид не влияет
    out:WriteUByte(look.skin or 0)
    out:WriteUByte(look.face or 0)
    out:WriteUByte(look.hair or 0)
    out:WriteUByte(look.hairColor or 0)
    out:WriteUByte(look.beard or 0)
    out:WriteULong(0) -- гильдия
    for i = 1, #Outfits.SLOTS do out:WriteULong(DisplayOfItem(look.items and look.items[i])) end
    player:SendPacket(out)
    return false -- ответили сами
end

RegisterPacketEvent(CMSG_GET_MIRRORIMAGE_DATA, PACKET_EVENT_ON_RECEIVE, function(...)
    local ok, res = pcall(OnMirrorRequest, ...)
    if not ok then print("[Chronicles] outfits: " .. tostring(res)) return end
    return res
end)

print("[Chronicles] outfits.lua loaded")
