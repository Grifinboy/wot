--[[
  Хроники Азерота — мастер «Создать NPC» (WoW 3.3.5a, только для GM).
  Шаги: 1 Сторона → 2 Раса → 3 Пол → 4 Внешность → 5 Одежда → 6 Имя.
  NPC появляется перед тобой после шага «Пол», дальше каждая правка видна сразу на нём.
  Открыть: /npc, кнопка «Создать NPC…» в билдере (/sb → «Сцена») или ChroniclesNpcWizard_Open().
  Если в билдере выбран NPC с видом персонажа, мастер открывается сразу на «Внешности» для него.

  Сервер: команды .scene human / look / wear / copyme / name / save (lua/server/editor/scene_look.lua).
  Ответ о виде — служебная строка [SCN]look~… (её прячет из чата и этот файл, и билдер).
]]

local W, H = 460, 500
local AF = "Interface\\AchievementFrame\\"
local STEPS = { "Сторона", "Раса", "Пол", "Внешность", "Одежда", "Имя" }

local SIDES = {
    { key = "horde",    title = "Орда",       faction = 29, icon = "Interface\\Icons\\INV_BannerPVP_01" },
    { key = "alliance", title = "Альянс",     faction = 11, icon = "Interface\\Icons\\INV_BannerPVP_02" },
    { key = "neutral",  title = "Мирный",     faction = 35, icon = "Interface\\Icons\\INV_Misc_Note_02" },
    { key = "enemy",    title = "Враг всем",  faction = 14, icon = "Interface\\Icons\\Ability_Warrior_Rampage" },
}
local RACES = {
    { id = 2,  title = "Орк",         file = "Orc",      side = "horde" },
    { id = 5,  title = "Нежить",      file = "Undead",   side = "horde" },
    { id = 6,  title = "Таурен",      file = "Tauren",   side = "horde" },
    { id = 8,  title = "Тролль",      file = "Troll",    side = "horde" },
    { id = 10, title = "Эльф крови",  file = "Bloodelf", side = "horde" },
    { id = 1,  title = "Человек",     file = "Human",    side = "alliance" },
    { id = 3,  title = "Дворф",       file = "Dwarf",    side = "alliance" },
    { id = 4,  title = "Ночной эльф", file = "Nightelf", side = "alliance" },
    { id = 7,  title = "Гном",        file = "Gnome",    side = "alliance" },
    { id = 11, title = "Дреней",      file = "Draenei",  side = "alliance" },
}
local RACE = {}
for _, r in ipairs(RACES) do RACE[r.id] = r end
local function RaceIcon(r, gender)
    return "Interface\\Icons\\Achievement_Character_" .. r.file .. "_" .. (gender == 1 and "Female" or "Male")
end

-- Черты внешности: поле в строке look, команда, верхняя граница (у разных рас вариантов меньше)
local FEATURES = {
    { key = "skin",      title = "Цвет кожи",  max = 15 },
    { key = "face",      title = "Лицо",       max = 15 },
    { key = "hair",      title = "Причёска",   max = 23 },
    { key = "haircolor", title = "Цвет волос", max = 15 },
    { key = "beard",     title = "Борода / украшения", max = 10 },
}

-- Слоты одежды: ключ команды .scene wear clear, слот персонажа (для пустой иконки)
local SLOTS = {
    { key = "head",     inv = "HeadSlot",     title = "Голова" },
    { key = "shoulder", inv = "ShoulderSlot", title = "Плечи" },
    { key = "back",     inv = "BackSlot",     title = "Плащ" },
    { key = "chest",    inv = "ChestSlot",    title = "Грудь" },
    { key = "shirt",    inv = "ShirtSlot",    title = "Рубашка" },
    { key = "tabard",   inv = "TabardSlot",   title = "Гербовая накидка" },
    { key = "wrist",    inv = "WristSlot",    title = "Запястья" },
    { key = "hands",    inv = "HandsSlot",    title = "Кисти рук" },
    { key = "waist",    inv = "WaistSlot",    title = "Пояс" },
    { key = "legs",     inv = "LegsSlot",     title = "Ноги" },
    { key = "feet",     inv = "FeetSlot",     title = "Ступни" },
    { key = "main",     inv = "MainHandSlot", title = "Правая рука", weapon = 1 },
    { key = "off",      inv = "SecondaryHandSlot", title = "Левая рука", weapon = 2 },
    { key = "ranged",   inv = "RangedSlot",   title = "Дальний бой", weapon = 3 },
}
-- Порядок предметов в строке look (как в пакете сервера)
local LOOK_ORDER = { "head", "shoulder", "shirt", "chest", "waist", "legs", "feet", "wrist", "hands", "back", "tabard" }

local Z = { step = 1, side = nil, race = nil, gender = nil, look = nil, waiting = false }

local function Send(cmd) SendChatMessage(cmd, "SAY") end
local function Scene(cmd) Send(".scene " .. cmd) end
local function Say(text) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100[Мастер NPC]|r " .. text) end

------------------------------------------------------------------------
-- Окно (оформление как у билдера: окно достижений)
------------------------------------------------------------------------
local f = CreateFrame("Frame", "ChroniclesNpcWizardFrame", UIParent)
f:SetWidth(W)
f:SetHeight(H)
f:SetPoint("CENTER", UIParent, "CENTER", -300, 40)
f:SetFrameStrata("DIALOG")
f:SetToplevel(true)
f:SetBackdrop({ edgeFile = AF .. "UI-Achievement-WoodBorder", tile = true, tileSize = 32, edgeSize = 64,
    insets = { left = 5, right = 5, top = 5, bottom = 5 } })
do
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\TutorialFrame\\TutorialFrameBackground")
    bg:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -16)
    bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)
    local function Corner(point, x, y, l, r, t, b)
        local tx = f:CreateTexture(nil, "OVERLAY")
        tx:SetTexture(AF .. "UI-Achievement-WoodBorder-Corner")
        tx:SetWidth(64); tx:SetHeight(64)
        tx:SetPoint(point, f, point, x, y)
        tx:SetTexCoord(l, r, t, b)
    end
    Corner("TOPLEFT", 4, -2, 0, 1, 0, 1)
    Corner("TOPRIGHT", -4, -2, 1, 0, 0, 1)
    Corner("BOTTOMLEFT", 4, 3, 0, 1, 1, 0)
    Corner("BOTTOMRIGHT", -4, 3, 1, 0, 1, 0)
end
f:EnableMouse(true)
f:SetMovable(true)
f:SetClampedToScreen(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
f:Hide()
tinsert(UISpecialFrames, "ChroniclesNpcWizardFrame")

local banner = f:CreateTexture(nil, "OVERLAY")
banner:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
banner:SetWidth(300); banner:SetHeight(64)
banner:SetPoint("TOP", f, "TOP", 0, 12)
local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", f, "TOP", 0, -1)
title:SetText("Создать NPC")
local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

local function Btn(parent, text, w, x, y, onClick, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(w); b:SetHeight(h or 22)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end
local function Label(parent, text, x, y, font, width)
    local l = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
    l:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    l:SetText(text)
    if width then l:SetWidth(width); l:SetJustifyH("LEFT") end
    return l
end
local function Tip(frame, head, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(head)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Большая кнопка-иконка с подписью (как выбор расы при создании персонажа)
local function IconBtn(parent, size, x, y, caption, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(size); b:SetHeight(size)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(b)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.glow = b:CreateTexture(nil, "OVERLAY")
    b.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.glow:SetBlendMode("ADD")
    b.glow:SetAllPoints(b)
    b.glow:Hide()
    b.caption = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.caption:SetPoint("TOP", b, "BOTTOM", 0, -3)
    b.caption:SetWidth(size + 30)
    b.caption:SetText(caption or "")
    b:SetScript("OnClick", onClick)
    return b
end

-- Полоса шагов сверху
local stepText = Label(f, "", 26, -30, "GameFontHighlightSmall", W - 52)
stepText:SetJustifyH("CENTER")
local hint = Label(f, "", 26, -50, "GameFontDisableSmall", W - 52)
hint:SetJustifyH("CENTER")
hint:SetHeight(26)

local pages = {}
for i = 1, #STEPS do
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -80)
    p:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -24, 56)
    p:Hide()
    pages[i] = p
end

local backBtn, nextBtn
local Show -- Show(step)

local function SetGlow(btns, pickFn)
    for _, b in ipairs(btns) do if pickFn(b) then b.glow:Show() else b.glow:Hide() end end
end

------------------------------------------------------------------------
-- 1. Сторона
------------------------------------------------------------------------
local sideBtns = {}
do
    local p = pages[1]
    for i, s in ipairs(SIDES) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local b = IconBtn(p, 64, 70 + col * 200, -20 - row * 130, s.title, function()
            Z.side = s
            if Z.look then Scene("faction " .. s.faction) end -- NPC уже есть: только сменить сторону
            if Z.race and s.key ~= "neutral" and s.key ~= "enemy" and RACE[Z.race].side ~= s.key then Z.race = nil end
            Show(2)
        end)
        b.icon:SetTexture(s.icon)
        b.side = s
        Tip(b, s.title, s.key == "neutral" and "Ни на кого не нападает." or s.key == "enemy" and "Нападает на всех игроков (сторона 14)." or ("Свой для игроков " .. s.title .. "."))
        sideBtns[i] = b
    end
end

------------------------------------------------------------------------
-- 2. Раса
------------------------------------------------------------------------
local raceBtns = {}
do
    local p = pages[2]
    for i = 1, 10 do
        local b = IconBtn(p, 48, 0, 0, "", function(self)
            Z.race = self.race.id
            if Z.look then Scene("look race " .. Z.race) end -- NPC уже есть: сменить расу на нём
            Show(3)
        end)
        raceBtns[i] = b
    end
end
local function LayoutRaces()
    local list = {}
    for _, r in ipairs(RACES) do
        if not Z.side or Z.side.key == "neutral" or Z.side.key == "enemy" or r.side == Z.side.key then list[#list + 1] = r end
    end
    local perRow = 5
    for i, b in ipairs(raceBtns) do
        local r = list[i]
        b.race = r
        if r then
            local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", pages[2], "TOPLEFT", 14 + col * 80, -20 - row * 110)
            b.icon:SetTexture(RaceIcon(r, Z.gender or 0))
            b.caption:SetText(r.title)
            b:Show()
        else
            b:Hide()
        end
    end
    SetGlow(raceBtns, function(b) return b.race and b.race.id == Z.race end)
end

------------------------------------------------------------------------
-- 3. Пол (здесь NPC и создаётся)
------------------------------------------------------------------------
local genderBtns = {}
do
    local p = pages[3]
    for g = 0, 1 do
        local b = IconBtn(p, 64, 90 + g * 160, -30, g == 0 and "Мужчина" or "Женщина", function()
            Z.gender = g
            if Z.look then
                Scene("look gender " .. g) -- NPC уже есть: сменить пол на нём
            else
                Z.waiting = true
                Scene("human " .. Z.race .. " " .. g .. " " .. (Z.side and Z.side.faction or 35))
            end
            Show(4)
        end)
        b.gender = g
        genderBtns[g + 1] = b
    end
    Label(p, "NPC появится на твоём месте, лицом туда же, куда смотришь ты.\nСцена должна быть открыта (/sb → «Сцена»).", 10, -150, "GameFontHighlightSmall", W - 68)
end

------------------------------------------------------------------------
-- 4. Внешность
------------------------------------------------------------------------
local featRows = {}
do
    local p = pages[4]
    for i, ft in ipairs(FEATURES) do
        local y = -10 - (i - 1) * 36
        Label(p, ft.title, 10, y - 4, "GameFontNormal")
        local val = Label(p, "0", 250, y - 4, "GameFontHighlight")
        val:SetWidth(40); val:SetJustifyH("CENTER")
        local function Step(d)
            if not Z.look then Say("Подожди, NPC ещё создаётся.") return end
            local v = (Z.look[ft.key] or 0) + d
            if v < 0 then v = ft.max elseif v > ft.max then v = 0 end
            Z.look[ft.key] = v
            val:SetText(v)
            Scene("look " .. ft.key .. " " .. v)
        end
        local prev = CreateFrame("Button", nil, p)
        prev:SetWidth(32); prev:SetHeight(32)
        prev:SetPoint("TOPLEFT", p, "TOPLEFT", 210, y + 4)
        prev:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
        prev:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
        prev:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        prev:SetScript("OnClick", function() Step(-1) end)
        local nxt = CreateFrame("Button", nil, p)
        nxt:SetWidth(32); nxt:SetHeight(32)
        nxt:SetPoint("TOPLEFT", p, "TOPLEFT", 296, y + 4)
        nxt:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
        nxt:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
        nxt:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        nxt:SetScript("OnClick", function() Step(1) end)
        featRows[i] = { ft = ft, val = val }
    end
    Btn(p, "Случайно", 120, 10, -196, function()
        if not Z.look then return end
        for _, row in ipairs(featRows) do
            local v = math.random(0, math.min(row.ft.max, 7)) -- небольшие номера есть у всех рас
            Z.look[row.ft.key] = v
            row.val:SetText(v)
            Scene("look " .. row.ft.key .. " " .. v)
        end
    end)
    local copy = Btn(p, "Скопировать с меня", 160, 140, -196, function() Scene("copyme") end)
    Tip(copy, "Скопировать с меня", "Раса, пол, лицо, причёска и всё надетое (с оружием) — как у твоего персонажа (.scene copyme).")
    Label(p, "Смотри на NPC перед собой: он меняется сразу. Если черта не меняется, у этой расы меньше вариантов, листай назад.", 10, -230, "GameFontDisableSmall", W - 68)
end

------------------------------------------------------------------------
-- 5. Одежда
------------------------------------------------------------------------
local slotBtns = {}
do
    local p = pages[5]
    for i, s in ipairs(SLOTS) do
        local col, row
        if s.weapon then col, row = s.weapon - 1, 6
        else col, row = (i - 1) % 2, math.floor((i - 1) / 2) end
        local b = CreateFrame("Button", nil, p)
        b:SetWidth(32); b:SetHeight(32)
        b:SetPoint("TOPLEFT", p, "TOPLEFT", (s.weapon and 40 or 10) + col * 200, -4 - row * 40)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints(b)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b.text = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", b, "RIGHT", 6, 0)
        b.text:SetWidth(150)
        b.text:SetJustifyH("LEFT")
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.slot = s
        b:SetScript("OnClick", function(self, button)
            if button == "RightButton" then Scene("wear clear " .. s.key) return end
            if not ChroniclesArmory_Pick then Say("Нет окна Армори (Armory.lua).") return end
            ChroniclesArmory_Pick("item", function(id) Scene("wear " .. id) end, s.title .. ": выбери предмет")
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if self.item and self.item > 0 then GameTooltip:SetHyperlink("item:" .. self.item)
            else GameTooltip:SetText(s.title) end
            GameTooltip:AddLine("Левый клик — выбрать в Армори, правый — снять.", 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        slotBtns[s.key] = b
    end
    Btn(p, "Снять всё", 120, 10, -296, function() Scene("wear clear all") end)
    local copy = Btn(p, "Как на мне", 120, 140, -296, function() Scene("copyme") end)
    Tip(copy, "Как на мне", "Внешность и все надетые вещи — как у тебя (.scene copyme).")
end

local function ItemIcon(id)
    return (GetItemIcon and GetItemIcon(id)) or select(10, GetItemInfo(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function RefreshSlots()
    for _, s in ipairs(SLOTS) do
        local b = slotBtns[s.key]
        local id = 0
        if Z.look then
            if s.weapon then id = Z.look.weapons[s.weapon] or 0
            else
                for k, key in ipairs(LOOK_ORDER) do if key == s.key then id = Z.look.items[k] or 0 end end
            end
        end
        b.item = id
        if id > 0 then
            b.icon:SetTexture(ItemIcon(id))
            b.text:SetText(GetItemInfo(id) or ("предмет " .. id))
        else
            local _, tex = GetInventorySlotInfo(s.inv)
            b.icon:SetTexture(tex)
            b.text:SetText("|cff808080" .. s.title .. "|r")
        end
    end
end

------------------------------------------------------------------------
-- 6. Имя
------------------------------------------------------------------------
local eName, eSub
do
    local p = pages[6]
    Label(p, "Имя", 10, -14)
    eName = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    eName:SetWidth(260); eName:SetHeight(20)
    eName:SetPoint("TOPLEFT", p, "TOPLEFT", 110, -10)
    eName:SetAutoFocus(false)
    Label(p, "Подпись", 10, -48)
    eSub = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    eSub:SetWidth(260); eSub:SetHeight(20)
    eSub:SetPoint("TOPLEFT", p, "TOPLEFT", 110, -44)
    eSub:SetAutoFocus(false)
    Label(p, "Подпись — строка под именем, например «Страж Оргриммара». Можно оставить пустой.", 10, -76, "GameFontDisableSmall", W - 68)
    for _, e in ipairs({ eName, eSub }) do
        e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    end
end

------------------------------------------------------------------------
-- Кнопки внизу и переключение шагов
------------------------------------------------------------------------
backBtn = Btn(f, "<< Назад", 110, 26, -(H - 46), function() if Z.step > 1 then Show(Z.step - 1) end end)
nextBtn = Btn(f, "Далее >>", 130, W - 156, -(H - 46), nil)

local HINTS = {
    "Чей это NPC? От этого зависит, на кого он нападёт и какие расы можно выбрать.",
    "Выбери расу.",
    "Выбери пол. После этого NPC появится перед тобой.",
    "Стрелками листай варианты. NPC перед тобой меняется сразу.",
    "Левый клик по слоту — найти предмет в Армори, правый — снять. Оружие идёт в руки.",
    "Дай NPC имя и сохрани сцену.",
}

local function Finish()
    local name = (eName:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local sub = (eSub:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name ~= "" then Scene("name " .. name .. (sub ~= "" and (" ; " .. sub) or "")) end
    -- имя применяется через пару секунд (новый шаблон), сохраняем после
    local t, saved = 0, false
    local timer = CreateFrame("Frame")
    timer:SetScript("OnUpdate", function(self, el)
        t = t + el
        if not saved and t > (name ~= "" and 3.5 or 0) then
            saved = true
            Scene("save")
            self:SetScript("OnUpdate", nil)
        end
    end)
    Say("Готово. NPC добавлен в сцену" .. (name ~= "" and (" как «" .. name .. "»") or "") .. ", сцена сохраняется.")
    f:Hide()
end

Show = function(step)
    Z.step = step
    for i, p in ipairs(pages) do if i == step then p:Show() else p:Hide() end end
    local parts = {}
    for i, s in ipairs(STEPS) do
        parts[i] = (i == step and "|cffffffff" or i < step and "|cffffd100" or "|cff808080") .. i .. ". " .. s .. "|r"
    end
    stepText:SetText(table.concat(parts, "  ·  "))
    hint:SetText(HINTS[step])
    -- Назад к шагам 1–3 после создания NPC не создаёт второго: сторона, раса и пол меняются на том же NPC
    if step > 1 then backBtn:Enable() else backBtn:Disable() end
    nextBtn:SetScript("OnClick", function()
        if step == 6 then Finish() elseif step >= 4 then Show(step + 1) end
    end)
    nextBtn:SetText(step == 6 and "Готово" or "Далее >>")
    if step <= 3 then nextBtn:Disable() else nextBtn:Enable() end
    if step == 1 then SetGlow(sideBtns, function(b) return b.side == Z.side end) end
    if step == 2 then LayoutRaces() end
    if step == 3 then
        local r = RACE[Z.race]
        for _, b in ipairs(genderBtns) do
            b.icon:SetTexture(RaceIcon(r, b.gender))
        end
        SetGlow(genderBtns, function(b) return b.gender == Z.gender end)
    end
    if step == 4 then
        for _, row in ipairs(featRows) do row.val:SetText(Z.look and Z.look[row.ft.key] or "…") end
    end
    if step == 5 then RefreshSlots() end
    title:SetText(Z.race and step > 2 and ("Создать NPC: " .. RACE[Z.race].title) or "Создать NPC")
end

------------------------------------------------------------------------
-- Ответ сервера: [SCN]look~i~раса~пол~кожа~лицо~волосы~цвет~борода~предметы~оружие~сторона~имя
------------------------------------------------------------------------
local function OnLook(line)
    local p = {}
    for part in (line .. "~"):gmatch("([^~]*)~") do p[#p + 1] = part end
    if p[2] == "none" or tonumber(p[3] or 0) == 0 then
        Z.look = nil
        return
    end
    local L = { race = tonumber(p[3]), gender = tonumber(p[4]), skin = tonumber(p[5]), face = tonumber(p[6]),
                hair = tonumber(p[7]), haircolor = tonumber(p[8]), beard = tonumber(p[9]), items = {}, weapons = {} }
    for v in (p[10] or ""):gmatch("[^,]+") do L.items[#L.items + 1] = tonumber(v) or 0 end
    for v in (p[11] or ""):gmatch("[^,]+") do L.weapons[#L.weapons + 1] = tonumber(v) or 0 end
    Z.look, Z.waiting = L, false
    Z.race, Z.gender = L.race, L.gender
    if p[13] and p[13] ~= "" and eName:GetText() == "" then eName:SetText(p[13]) end
    if f:IsShown() then Show(Z.step) end
end

ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
    if type(msg) ~= "string" or msg:sub(1, 10) ~= "[SCN]look~" then return false end
    if Z.lastMsg ~= msg or Z.lastAt ~= GetTime() then -- фильтр вызывается для каждого окна чата
        Z.lastMsg, Z.lastAt = msg, GetTime()
        OnLook(msg:sub(6))
    end
    return true
end)
-- после правок предметы догружаются клиентом: обновить иконки
local refresh = CreateFrame("Frame")
refresh:RegisterEvent("GET_ITEM_INFO_RECEIVED")
refresh:SetScript("OnEvent", function() if f:IsShown() and Z.step == 5 then RefreshSlots() end end)

------------------------------------------------------------------------
-- Открытие
------------------------------------------------------------------------
function ChroniclesNpcWizard_Open(step)
    Z.step, Z.side, Z.race, Z.gender, Z.look = 1, nil, nil, nil, nil
    eName:SetText(""); eSub:SetText("")
    f:Show()
    Show(step or 1)
    if not step then Scene("look") end -- если выбран NPC с видом персонажа — сразу к «Внешности»
    -- ответ придёт строкой look: тогда перейти к шагу 4
    Z.jumpOnLook = not step
end

local origOnLook = OnLook
OnLook = function(line)
    origOnLook(line)
    if Z.jumpOnLook then
        Z.jumpOnLook = false
        if Z.look and Z.step == 1 then Show(4) end
    end
end

SLASH_CHRONICLESNPC1 = "/npc"
SlashCmdList["CHRONICLESNPC"] = function()
    if f:IsShown() then f:Hide() else ChroniclesNpcWizard_Open() end
end
