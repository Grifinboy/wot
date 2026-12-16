--[[
  Хроники Азерота — билдер сцен (WoW 3.3.5a, только для GM).
  Кнопки отправляют серверу команды .scene ... / .prologue ..., а список строится по служебным
  ответам сервера [SCN]... (они спрятаны из чата). Открыть / закрыть: /builder (или /sb)

  Вкладки:
    «Сцены»    — сохранённые сцены: телепорт, показ, перенос сюда, копия, удаление, запуск пролога
    «Редактор» — расстановка: NPC, круг, имя, каст, модель, размер, анимация, сдвиг
    «Телепорт» — все точки телепорта сервера с поиском, перемещение кликом, свои точки
    «Главы»    — точки главы (поставить/перенестись/удалить), сцена главы и её NPC, запуск и этапы
    «Путь»     — все места проекта по порядку сюжета: пролог → Шаттрат → главы; «Далее»/«Назад»
  Кнопка «Армори» (или /arm) — справочник предметов, заклинаний, NPC и объектов (Armory.lua).
]]

local ADDON = "ChroniclesEditor"
local DB -- ChroniclesEditorDB (сохраняется между сессиями)

local state = { id = nil, map = nil, npcs = 0, objs = 0, selKind = "", selI = 0, rows = {}, pending = {} }
local files, filesPending, fileSel = {}, {}, nil
local teles, telesPending, teleOffset = {}, {}, 0
local TELE_ROWS = 18
local offset, fileOffset = 0, 0
local ROWS, FILE_ROWS = 9, 10

------------------------------------------------------------------------
-- Связь с сервером
------------------------------------------------------------------------
local function Send(cmd) SendChatMessage(cmd, "SAY") end
local function Scene(cmd) Send(".scene " .. cmd) end
local function Do(cmd) Scene(cmd); Scene("dump") end -- действие + обновить список
local function Chapter(cmd) Send(".chapter " .. cmd) end

-- Отложенный вызов (в 3.3.5 нет C_Timer)
local later = {}
local timer = CreateFrame("Frame")
timer:SetScript("OnUpdate", function(_, elapsed)
    for i = #later, 1, -1 do
        local t = later[i]
        t.left = t.left - elapsed
        if t.left <= 0 then table.remove(later, i); t.fn() end
    end
end)
local function Later(sec, fn) table.insert(later, { left = sec, fn = fn }) end

------------------------------------------------------------------------
-- Окно и вкладки
------------------------------------------------------------------------
local f = CreateFrame("Frame", "ChroniclesEditorFrame", UIParent)
f:SetWidth(380)
f:SetHeight(770)
f:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
f:SetFrameStrata("DIALOG")
f:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
})
f:EnableMouse(true)
f:SetMovable(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if DB then
        local point, _, rel, x, y = self:GetPoint()
        DB.pos = { point, rel, x, y }
    end
end)
f:Hide()
tinsert(UISpecialFrames, "ChroniclesEditorFrame") -- закрывается по Esc

local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
-- Справочник предметов/заклинаний/NPC (Armory.lua)
local armBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
armBtn:SetWidth(64)
armBtn:SetHeight(20)
armBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -14)
armBtn:SetText("Армори")
armBtn:SetScript("OnClick", function() if SlashCmdList["CHRONICLESARMORY"] then SlashCmdList["CHRONICLESARMORY"]("") end end)
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
title:SetPoint("TOP", f, "TOP", 0, -18)
title:SetText("Хроники: билдер  |cff999999v0.7|r")

local function Page()
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -62)
    p:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    p:Hide()
    return p
end
local pScenes, pEdit, pTele, pChap, pRoute = Page(), Page(), Page(), Page(), Page()

-- Помощники: всё создаётся на текущей странице cur
local cur = f
local function Label(text, x, y, font)
    local l = cur:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
    l:SetPoint("TOPLEFT", cur, "TOPLEFT", x, y)
    l:SetText(text)
    return l
end

local function Btn(text, w, x, y, onClick, parent)
    parent = parent or cur
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(w)
    b:SetHeight(22)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function Edit(w, x, y, default)
    local e = CreateFrame("EditBox", nil, cur, "InputBoxTemplate")
    e:SetWidth(w)
    e:SetHeight(20)
    e:SetPoint("TOPLEFT", cur, "TOPLEFT", x + 5, y)
    e:SetAutoFocus(false)
    e:SetText(default or "")
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return e
end

local function Val(e) return ((e:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function ListRow(parent, x, y, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(336)
    b:SetHeight(18)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    bg:SetTexture(1, 0.82, 0, 0.25)
    bg:Hide()
    b.bg = bg
    local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t:SetPoint("LEFT", b, "LEFT", 4, 0)
    t:SetWidth(330)
    t:SetJustifyH("LEFT")
    b.text = t
    b:SetScript("OnClick", onClick)
    return b
end

local tabs = {}
local pages = {}
local TAB_TITLE = { scenes = "Сцены", edit = "Редактор", tele = "Телепорт", chap = "Главы", route = "Путь" }
local route = { items = {}, pending = {}, cur = 0, sel = 0, offset = 0 }
local chap = { list = {}, listPending = {}, id = nil, pts = {}, npcs = {}, scenes = {}, stages = {}, sel = nil }
local NO_SERVER = "|cffff6060Сервер не ответил. На сервере: cd ~/wot && git pull, затем reload ale.|r"
local function ChapterDump()
    chap.waiting = true
    Chapter("dump" .. (chap.id and (" " .. chap.id) or ""))
    Later(3, function() if chap.waiting and chap.head then chap.head:SetText(NO_SERVER) end end)
end
local function ShowTab(name)
    for k, page in pairs(pages) do
        if k == name then page:Show() else page:Hide() end
        tabs[k]:SetText(k == name and ("|cffffffff[ " .. TAB_TITLE[k] .. " ]|r") or TAB_TITLE[k])
    end
    if DB then DB.tab = name end
    if name == "scenes" then Scene("ls")
    elseif name == "edit" then Scene("dump")
    elseif name == "tele" and #teles == 0 then Scene("telelist")
    elseif name == "chap" then ChapterDump()
    elseif name == "route" then
        route.waiting = true
        Send(".route")
        Later(3, function() if route.waiting and route.head then route.head:SetText(NO_SERVER) end end)
    end
end
pages.scenes, pages.edit, pages.tele, pages.chap, pages.route = pScenes, pEdit, pTele, pChap, pRoute
tabs.route = Btn("Путь", 66, 20, -36, function() ShowTab("route") end, f)
tabs.scenes = Btn("Сцены", 66, 88, -36, function() ShowTab("scenes") end, f)
tabs.edit = Btn("Редактор", 66, 156, -36, function() ShowTab("edit") end, f)
tabs.tele = Btn("Телепорт", 66, 224, -36, function() ShowTab("tele") end, f)
tabs.chap = Btn("Главы", 66, 292, -36, function() ShowTab("chap") end, f)

------------------------------------------------------------------------
-- Вкладка «Сцены»
------------------------------------------------------------------------
cur = pScenes
local fileRows = {}
local fileSelText
local RefreshFiles

Btn("Обновить список", 140, 20, -6, function() Scene("ls") end)
Label("Клик по строке выбирает сцену", 172, -11)

for i = 1, FILE_ROWS do
    fileRows[i] = ListRow(pScenes, 22, -34 - (i - 1) * 19, function(self)
        if self.file then fileSel = self.file.id; RefreshFiles() end
    end)
end
Btn("Выше", 70, 20, -226, function() fileOffset = math.max(0, fileOffset - FILE_ROWS); RefreshFiles() end)
Btn("Ниже", 70, 94, -226, function()
    if fileOffset + FILE_ROWS < #files then fileOffset = fileOffset + FILE_ROWS end
    RefreshFiles()
end)

Label("|cffffd100Выбранная сцена|r", 22, -258, "GameFontNormal")
fileSelText = Label("не выбрана", 22, -278, "GameFontHighlight")

local function WithSel(fn) return function() if fileSel then fn(fileSel) end end end
Btn("Телепорт к сцене", 160, 20, -300, WithSel(function(id) Scene("goto " .. id) end))
Btn("Показать на 60 с", 160, 186, -300, WithSel(function(id) Scene("play " .. id) end))
Btn("Открыть для правки", 160, 20, -326, WithSel(function(id) Scene("edit " .. id); ShowTab("edit") end))
Btn("Перенести сюда", 160, 186, -326, WithSel(function(id) Scene("moveto " .. id); ShowTab("edit") end))
local hint = Label("«Перенести сюда»: сцена встанет вокруг тебя (точка души = ты, поворот = твой взгляд), затем «Сохранить» в редакторе.", 22, -354)
hint:SetWidth(336)
hint:SetJustifyH("LEFT")

Label("Копия как", 22, -386)
local eCopy = Edit(140, 92, -382, "")
Btn("Копировать", 100, 246, -382, WithSel(function(id)
    local to = Val(eCopy)
    if to ~= "" then Scene("copy " .. id .. " " .. to) end
end))

local delArmed = false
local bDel
bDel = Btn("Удалить сцену", 160, 20, -410, WithSel(function(id)
    if not delArmed then
        delArmed = true
        bDel:SetText("|cffff4040Точно удалить?|r")
        return
    end
    delArmed = false
    bDel:SetText("Удалить сцену")
    Scene("remove " .. id)
    fileSel = nil
end))

Label("|cffffd100Запуск|r", 22, -446, "GameFontNormal")
Btn("Пролог за Орду", 160, 20, -468, function() Send(".prologue horde") end)
Btn("Пролог за Альянс", 160, 186, -468, function() Send(".prologue alliance") end)
local hint2 = Label("Пролог Орды берёт сцену prologue_horde, Альянса — prologue_alliance. Запускается твоим персонажем: перенос, сцена, затем Шаттрат.", 22, -496)
hint2:SetWidth(336)
hint2:SetJustifyH("LEFT")

RefreshFiles = function()
    for i = 1, FILE_ROWS do
        local b = fileRows[i]
        local r = files[fileOffset + i]
        b.file = r
        if r then
            b.text:SetText(string.format("%s   |cff999999карта %s, NPC %s, объектов %s|r", r.id, r.map, r.npcs, r.objs))
            if r.id == fileSel then b.bg:Show() else b.bg:Hide() end
            b:Show()
        else
            b:Hide()
        end
    end
    fileSelText:SetText(fileSel or "не выбрана")
    if delArmed then delArmed = false; bDel:SetText("Удалить сцену") end
end

------------------------------------------------------------------------
-- Вкладка «Редактор»
------------------------------------------------------------------------
cur = pEdit

Label("Сцена:", 22, -10)
local eScene = Edit(170, 72, -6, "prologue_horde")
Btn("Новая", 70, 20, -32, function() Do("new " .. Val(eScene)) end)
Btn("Открыть", 75, 92, -32, function() Do("edit " .. Val(eScene)) end)
Btn("Сохранить", 85, 169, -32, function() Do("save") end)
Btn("Закрыть", 75, 256, -32, function() Do("stop") end)
Btn("Душа стоит здесь", 150, 20, -58, function() Do("anchor") end)
Btn("Обновить", 90, 175, -58, function() Scene("dump") end)
Btn("Очистить вокруг", 100, 268, -58, function() Do("clear") end)

-- NPC
Label("|cffffd100Поставить NPC|r", 22, -90, "GameFontNormal")
Label("Entry", 22, -114)
local eEntry = Edit(60, 55, -110, "3030")
Label("Метка", 130, -114)
local eTag = Edit(70, 168, -110, "")
Btn("Поставить", 85, 260, -110, function()
    local tag = Val(eTag)
    Do("npc " .. Val(eEntry) .. (tag ~= "" and (" " .. tag) or ""))
end)
Btn("Таурен-шаман", 110, 20, -136, function() eEntry:SetText("3030") end)
Btn("Эльф-друид", 100, 133, -136, function() eEntry:SetText("4217") end)
Btn("Всем руки вверх", 115, 236, -136, function() Do("emoteall 468") end)

Label("Круг: шт", 22, -166)
local eCount = Edit(28, 72, -162, "8")
Label("радиус", 110, -166)
local eRadius = Edit(28, 150, -162, "10")
Label("анимация", 188, -166)
local eRingEmote = Edit(36, 240, -162, "468")
Btn("Круг", 60, 290, -162, function()
    Do("ring " .. Val(eEntry) .. " " .. Val(eCount) .. " " .. Val(eRadius) .. " " .. Val(eRingEmote))
end)

-- Выбранное
Label("|cffffd100Выбранное|r", 22, -196, "GameFontNormal")
local selText = Label("ничего не выбрано", 22, -216, "GameFontHighlightSmall")
selText:SetWidth(336)
selText:SetJustifyH("LEFT")
Btn("Ближайший", 88, 20, -236, function() Do("sel") end)
Btn("Сюда", 60, 111, -236, function() Do("move") end)
Btn("Лицом ко мне", 110, 174, -236, function() Do("face") end)
Btn("Удалить", 70, 287, -236, function() Do("del") end)

Label("Модель", 22, -266)
local eModel = Edit(55, 68, -262, "")
Btn("ОК", 36, 132, -262, function() Do("model " .. Val(eModel)) end)
Label("Размер", 182, -266)
local eScale = Edit(40, 226, -262, "1")
Btn("ОК", 36, 276, -262, function() Do("scale " .. Val(eScale)) end)

Label("Анимация", 22, -292)
local eEmote = Edit(45, 80, -288, "468")
Btn("ОК", 36, 132, -288, function() Do("emote " .. Val(eEmote)) end)
Label("Метка", 182, -292)
local eSelTag = Edit(55, 218, -288, "elder")
Btn("ОК", 36, 282, -288, function() Do("tag " .. Val(eSelTag)) end)

Label("Имя", 22, -318)
local eName = Edit(128, 46, -314, "")
Label("Подпись", 186, -318)
local eSub = Edit(82, 236, -314, "")
Btn("ОК", 36, 328, -314, function()
    local name, sub = Val(eName), Val(eSub)
    if name == "" then return end
    Do("name " .. name .. (sub ~= "" and (" ; " .. sub) or ""))
end)

local castTarget = "soul"
Label("Каст", 22, -344)
local eCast = Edit(52, 50, -340, "")
local bTarget
bTarget = Btn("на душу", 72, 112, -340, function()
    castTarget = (castTarget == "soul") and "self" or "soul"
    bTarget:SetText(castTarget == "soul" and "на душу" or "на себя")
end)
Label("кажд. с", 190, -344)
local eEvery = Edit(26, 234, -340, "0")
Btn("ОК", 36, 270, -340, function()
    if Val(eCast) ~= "" then Do("cast " .. Val(eCast) .. " " .. castTarget .. " " .. Val(eEvery)) end
end)
Btn("Убрать", 54, 308, -340, function() Do("cast 0") end)

-- Сдвиг выбранного (относительно того, куда смотришь ты)
Label("|cffffd100Сдвиг выбранного|r (относительно твоего взгляда)", 22, -370, "GameFontNormal")
Label("Шаг, м", 22, -396)
local eStep = Edit(32, 62, -392, "0.5")
local function Nudge(axis) return function() Do("nudge " .. axis .. " " .. Val(eStep)) end end
Btn("Вперёд", 62, 108, -392, Nudge("f"))
Btn("Назад", 58, 172, -392, Nudge("b"))
Btn("Выше", 52, 232, -392, Nudge("u"))
Btn("Ниже", 52, 286, -392, Nudge("d"))
Btn("Влево", 62, 108, -416, Nudge("l"))
Btn("Вправо", 58, 172, -416, Nudge("r"))
Btn("Пов. +15", 60, 232, -416, function() Do("nudge rot 15") end)
Btn("Пов. -15", 60, 294, -416, function() Do("nudge rot -15") end)

-- Список элементов сцены
local summary = Label("Сцена не открыта", 22, -448, "GameFontNormal")
local rowButtons = {}
local Refresh

for i = 1, ROWS do
    rowButtons[i] = ListRow(pEdit, 22, -468 - (i - 1) * 19, function(self)
        if self.row then Do("pick " .. self.row.kind .. " " .. self.row.i) end
    end)
end
Btn("Выше по списку", 120, 20, -644, function() offset = math.max(0, offset - ROWS); Refresh() end)
Btn("Ниже по списку", 120, 238, -644, function()
    if offset + ROWS < #state.rows then offset = offset + ROWS end
    Refresh()
end)

local function Describe(r)
    if r.kind == "npc" then
        local s = string.format("NPC %d: %s", r.i, r.entry)
        if r.name ~= "" then s = s .. " «" .. r.name .. "»" end
        if r.tag ~= "" then s = s .. " |cff88ff88[" .. r.tag .. "]|r" end
        if r.display ~= "" then s = s .. " модель " .. r.display end
        if tonumber(r.scale) and tonumber(r.scale) ~= 1 then s = s .. " x" .. r.scale end
        if r.emote ~= "0" then s = s .. " аним. " .. r.emote end
        if r.cast ~= "0" then s = s .. " каст " .. r.cast .. (r.castTarget == "self" and "→себя" or "→душу") end
        return s .. "  |cff999999" .. r.dist .. " м|r"
    end
    return string.format("Объект %d: %s  |cff999999%s м|r", r.i, r.entry, r.dist)
end

Refresh = function()
    if not state.id then
        summary:SetText("Сцена не открыта: «Новая» или «Открыть»")
    else
        summary:SetText(string.format("«%s», карта %s: NPC %d, объектов %d", state.id, state.map, state.npcs, state.objs))
        eScene:SetText(state.id)
    end
    local selected
    for i = 1, ROWS do
        local b = rowButtons[i]
        local r = state.rows[offset + i]
        b.row = r
        if r then
            b.text:SetText(Describe(r))
            if r.kind == state.selKind and r.i == state.selI then b.bg:Show() else b.bg:Hide() end
            b:Show()
        else
            b:Hide()
        end
    end
    for _, r in ipairs(state.rows) do
        if r.kind == state.selKind and r.i == state.selI then selected = r end
    end
    if selected then
        selText:SetText(Describe(selected))
        if selected.kind == "npc" then
            if selected.display ~= "" then eModel:SetText(selected.display) end
            eScale:SetText(selected.scale)
            eEmote:SetText(selected.emote)
            eName:SetText(selected.name)
            if selected.cast ~= "0" then
                eCast:SetText(selected.cast)
                eEvery:SetText(selected.castEvery)
                castTarget = selected.castTarget
                bTarget:SetText(castTarget == "soul" and "на душу" or "на себя")
            end
        end
    else
        selText:SetText("ничего не выбрано: «Ближайший» или клик по строке списка")
    end
end

------------------------------------------------------------------------
-- Вкладка «Телепорт»
------------------------------------------------------------------------
cur = pTele
local teleRows = {}
local RefreshTele

Label("Поиск", 22, -10)
local eFind = Edit(150, 62, -6, "")
local function Find() Scene("telelist " .. Val(eFind)) end
eFind:SetScript("OnEnterPressed", function(self) self:ClearFocus(); Find() end)
Btn("Найти", 70, 222, -6, Find)
Btn("Все", 50, 296, -6, function() eFind:SetText(""); Find() end)

local function Go(name) return function() Send(".tele " .. name) end end
Btn("Шаттрат", 80, 20, -32, Go("Shattrath"))
Btn("Святилище Ремула", 130, 102, -32, Go("ShrineOfRemulos"))
Btn("Лунная поляна", 110, 234, -32, Go("Moonglade"))
Btn("Чёрные топи", 110, 20, -56, Go("TheBlackMorass"))
Btn("Кузня Душ", 100, 132, -56, Go("TheForgeOfSoulsInstance"))
Btn("GM-остров", 90, 234, -56, Go("GMIsland"))

local teleSummary = Label("Клик по строке — перенестись туда", 22, -86, "GameFontNormal")
for i = 1, TELE_ROWS do
    teleRows[i] = ListRow(pTele, 22, -106 - (i - 1) * 19, function(self)
        if self.tele then Send(".tele " .. self.tele.name) end
    end)
end
Btn("Выше", 70, 20, -452, function() teleOffset = math.max(0, teleOffset - TELE_ROWS); RefreshTele() end)
Btn("Ниже", 70, 94, -452, function()
    if teleOffset + TELE_ROWS < #teles then teleOffset = teleOffset + TELE_ROWS end
    RefreshTele()
end)

Label("|cffffd100Свои точки|r", 22, -486, "GameFontNormal")
Label("Имя (латиницей, без пробелов)", 22, -508)
local eNewTele = Edit(150, 22, -524, "")
Btn("Сохранить это место", 140, 186, -524, function()
    local name = Val(eNewTele):gsub("%s", "_")
    if name == "" then return end
    Send(".tele add " .. name)
    eFind:SetText(name)
    Later(1.5, Find)
end)
local teleDelArmed, bTeleDel = false, nil
bTeleDel = Btn("Удалить точку с этим именем", 200, 22, -550, function()
    local name = Val(eNewTele)
    if name == "" then return end
    if not teleDelArmed then teleDelArmed = true; bTeleDel:SetText("|cffff4040Точно удалить?|r"); return end
    teleDelArmed = false
    bTeleDel:SetText("Удалить точку с этим именем")
    Send(".tele del " .. name)
    Later(1.5, Find)
end)

Label("|cffffd100Мои координаты|r (выделены — нажми Ctrl+C)", 22, -584, "GameFontNormal")
local ePos = Edit(330, 22, -604, "")
ePos:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
local posFormat = "plain"
local lastPos
local function ShowPos()
    if not lastPos then return end
    local p = lastPos
    local text
    if posFormat == "lua" then
        text = string.format("{ map = %s, x = %s, y = %s, z = %s, o = %s }", p.map, p.x, p.y, p.z, p.o)
    else
        text = string.format("map %s  x %s  y %s  z %s  o %s  (зона %s)", p.map, p.x, p.y, p.z, p.o, p.zone)
    end
    ePos:SetText(text)
    ePos:SetFocus()
    ePos:HighlightText()
end
Btn("Получить", 90, 20, -628, function() Scene("where") end)
local bFmt
bFmt = Btn("Формат: текст", 130, 114, -628, function()
    posFormat = (posFormat == "plain") and "lua" or "plain"
    bFmt:SetText(posFormat == "plain" and "Формат: текст" or "Формат: Lua")
    ShowPos()
end)

RefreshTele = function()
    teleSummary:SetText(#teles == 0 and "Ничего не найдено" or
        string.format("Найдено: %d%s. Клик по строке — перенестись", #teles, #teles >= 300 and "+ (уточни поиск)" or ""))
    for i = 1, TELE_ROWS do
        local b = teleRows[i]
        local r = teles[teleOffset + i]
        b.tele = r
        if r then
            b.text:SetText(r.name .. "   |cff999999" .. r.mapName .. "|r")
            b:Show()
        else
            b:Hide()
        end
    end
end

------------------------------------------------------------------------
-- Вкладка «Главы»
------------------------------------------------------------------------
cur = pChap
local RefreshChap
local CHAP_ROWS = 12
local ptRows, npcBtns, scnBtns = {}, {}, {}

local function Pool(list, n, w, x0, y, step, onClick)
    for i = 1, n do
        list[i] = Btn("", w, x0 + (i - 1) * step, y, function(self) if self.value then onClick(self.value) end end)
        list[i]:Hide()
    end
end
-- Выбор главы: фракция → глава (по уровню) → «Загрузить» (перенос к началу + сцена главы в редактор)
local TEAM_TITLE = { alliance = "Альянс", horde = "Орда" }
local ddTeam = CreateFrame("Frame", "ChroniclesChapTeamDD", pChap, "UIDropDownMenuTemplate")
ddTeam:SetPoint("TOPLEFT", pChap, "TOPLEFT", 2, -2)
UIDropDownMenu_SetWidth(ddTeam, 80)
local ddChap = CreateFrame("Frame", "ChroniclesChapListDD", pChap, "UIDropDownMenuTemplate")
ddChap:SetPoint("TOPLEFT", pChap, "TOPLEFT", 108, -2)
UIDropDownMenu_SetWidth(ddChap, 150)

local function ChapOfTeam(team)
    local out = {}
    for _, c in ipairs(chap.list) do if c.team == team then out[#out + 1] = c end end
    table.sort(out, function(a, b)
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return a.title < b.title
    end)
    return out
end
local function ChapLabel(c) return (c.level and c.level > 0 and ("ур. " .. c.level .. " — ") or "") .. c.title end

UIDropDownMenu_Initialize(ddTeam, function()
    for _, team in ipairs({ "alliance", "horde" }) do
        local info = UIDropDownMenu_CreateInfo()
        info.text, info.value, info.checked = TEAM_TITLE[team], team, chap.team_pick == team
        info.func = function()
            chap.team_pick = team
            if DB then DB.chapTeam = team end
            chap.pick = nil
            RefreshChap()
        end
        UIDropDownMenu_AddButton(info)
    end
end)
UIDropDownMenu_Initialize(ddChap, function()
    for _, c in ipairs(ChapOfTeam(chap.team_pick or "horde")) do
        local info = UIDropDownMenu_CreateInfo()
        info.text, info.value, info.checked = ChapLabel(c), c.id, chap.pick == c.id
        info.func = function() chap.pick = c.id; RefreshChap() end
        UIDropDownMenu_AddButton(info)
    end
end)
Btn("Загрузить", 76, 296, -4, function()
    local list = ChapOfTeam(chap.team_pick or "horde")
    local id = chap.pick or (list[1] and list[1].id)
    if not id then return end
    -- перенос к началу главы, затем сцена главы открывается в редакторе для правки
    chap.id, chap.sel = id, nil
    if DB then DB.chapter = id end
    Chapter("go " .. id)
    Later(1.5, ChapterDump)
    chap.openScene = true
    Later(3.5, function()
        if chap.openScene and chap.scene then
            chap.openScene = false
            if chap.sceneExists then Do("edit " .. chap.scene) else Do("new " .. chap.scene) end
        end
    end)
end)
local chapHead = Label("Глава не выбрана", 22, -36, "GameFontHighlight")
chap.head = chapHead
chapHead:SetWidth(336)
chapHead:SetJustifyH("LEFT")
local chapState = Label("", 22, -52, "GameFontNormalSmall")
chapState:SetWidth(336)
chapState:SetJustifyH("LEFT")

Label("|cffffd100Точки|r  (клик — перенестись)", 22, -74, "GameFontNormal")
Label("радиус", 236, -78)
local eRad = Edit(30, 278, -74, "6")
for i = 1, CHAP_ROWS do
    ptRows[i] = ListRow(pChap, 22, -96 - (i - 1) * 19, function(self)
        if not self.pt then return end
        chap.sel = self.pt.name
        if self.pt.set then Chapter("goto " .. self.pt.name); Later(1.5, ChapterDump) end
        RefreshChap()
    end)
end
local function WithPoint(fn) return function() if chap.sel then fn(chap.sel) end end end
local function AfterChange() Later(0.7, ChapterDump) end
Btn("Поставить здесь", 120, 20, -330, WithPoint(function(n)
    Chapter("point " .. n .. " " .. (tonumber(Val(eRad)) or 6)); AfterChange()
end))
Btn("Перенестись", 100, 144, -330, WithPoint(function(n) Chapter("goto " .. n); AfterChange() end))
local ptDelArmed, bPtDel = false, nil
bPtDel = Btn("Удалить", 80, 248, -330, WithPoint(function(n)
    if not ptDelArmed then ptDelArmed = true; bPtDel:SetText("|cffff4040Точно?|r") return end
    ptDelArmed = false; bPtDel:SetText("Удалить")
    Chapter("delpoint " .. n); AfterChange()
end))

Label("|cffffd100Сцена главы|r", 22, -362, "GameFontNormal")
local scnText = Label("", 120, -364)
local bOpenScene = Btn("Открыть сцену", 120, 20, -382, function()
    if not chap.scene then return end
    if chap.sceneExists then Do("edit " .. chap.scene) else Do("new " .. chap.scene) end
end)
Btn("Сохранить", 90, 144, -382, function() Do("save"); AfterChange() end)
Btn("Убрать черновик", 110, 238, -382, function() Do("stop") end)
local npcLabel = Label("Поставить NPC на моё место:", 22, -410)
Pool(npcBtns, 4, 82, 20, -426, 84, function(v) Do("npc " .. v.entry .. " " .. v.tag) end)
Pool(scnBtns, 2, 165, 20, -452, 168, function(id) Do((chap.scenes[id] and "edit " or "new ") .. id) end)
local scnHint = Label("Новая сцена: сначала встань туда, где появится группа (точка появления = ты).", 22, -478)
scnHint:SetWidth(336)
scnHint:SetJustifyH("LEFT")

Label("|cffffd100Запуск и проверка|r (с любой карты; для боя .gm off)", 22, -506, "GameFontNormal")
-- Без выбранной главы команды работают по главе, где ты стоишь (или главе твоей фракции)
local function ChapArg() return chap.id and (" " .. chap.id) or "" end
Btn("Запустить", 76, 20, -526, function() Chapter("test" .. ChapArg()); Later(4, ChapterDump) end)
Btn("Заново", 66, 98, -526, function() Chapter("restart"); Later(2, ChapterDump) end)
Btn("Стоп", 56, 166, -526, function() Chapter("stop"); AfterChange() end)
Btn("Статус", 64, 224, -526, function() Chapter("status"); AfterChange() end)
Btn("Проверить", 76, 290, -526, function() Chapter("check" .. ChapArg()) end)
Label("Тест с этапа (перенесёт и запустит):", 22, -556)
local ddStage = CreateFrame("Frame", "ChroniclesChapStageDD", pChap, "UIDropDownMenuTemplate")
ddStage:SetPoint("TOPLEFT", pChap, "TOPLEFT", 2, -568)
UIDropDownMenu_SetWidth(ddStage, 150)
UIDropDownMenu_Initialize(ddStage, function()
    for _, st in ipairs(chap.stages) do
        local info = UIDropDownMenu_CreateInfo()
        info.text, info.value, info.checked = st, st, chap.stagePick == st
        info.func = function() chap.stagePick = st; UIDropDownMenu_SetText(ddStage, st) end
        UIDropDownMenu_AddButton(info)
    end
end)
Btn("Тест с этапа", 110, 200, -570, function()
    if chap.stagePick then Chapter("test" .. ChapArg() .. " " .. chap.stagePick); Later(4, ChapterDump) end
end)
local chapHint = Label("Точки и сцены пишутся в файлы на сервере сразу. Глава сама стартует у игроков; у GM — кнопкой «Запустить».", 22, -604)
chapHint:SetWidth(336)
chapHint:SetJustifyH("LEFT")

-- Сброс прогресса (выбранный игрок, иначе ты сам); второй клик — подтверждение
Label("|cffffd100Прогресс персонажа|r (выбранного игрока или твой)", 22, -640, "GameFontNormal")
local function ConfirmBtn(text, w, x, y, cmd)
    local b, armed
    b = Btn(text, w, x, y, function()
        if not armed then
            armed = true
            b:SetText("|cffff4040Точно? Ещё раз|r")
            Later(4, function() if armed then armed = false; b:SetText(text) end end)
            return
        end
        armed = false
        b:SetText(text)
        Send(cmd)
        Later(3, ChapterDump)
    end)
    return b
end
ConfirmBtn("Пройти главы заново", 165, 20, -660, ".progress chapters")
ConfirmBtn("Сбросить всё (с пролога)", 165, 189, -660, ".progress all")

local function Fill(pool, items, text)
    for i, b in ipairs(pool) do
        local v = items[i]
        b.value = v
        if v then b:SetText(text(v)); b:Show() else b:Hide() end
    end
end

RefreshChap = function()
    -- выпадающие списки: фракция по умолчанию — выбранной главы, иначе Орда
    if not chap.team_pick then
        for _, c in ipairs(chap.list) do if c.id == chap.id then chap.team_pick = c.team end end
        chap.team_pick = chap.team_pick or (DB and DB.chapTeam) or "horde"
    end
    UIDropDownMenu_SetText(ddTeam, TEAM_TITLE[chap.team_pick] or "Фракция")
    local pickC
    for _, c in ipairs(chap.list) do if c.id == (chap.pick or chap.id) and c.team == chap.team_pick then pickC = c end end
    UIDropDownMenu_SetText(ddChap, pickC and ChapLabel(pickC) or (#ChapOfTeam(chap.team_pick) > 0 and "Выбери главу" or "Нет глав"))
    local hasStage = false
    for _, st in ipairs(chap.stages) do if st == chap.stagePick then hasStage = true end end
    if not hasStage then chap.stagePick = chap.stages[1] end
    UIDropDownMenu_SetText(ddStage, chap.stagePick or "—")
    if not chap.id then
        chapHead:SetText("Выбери фракцию и главу выше и нажми «Загрузить»")
        chapState:SetText("")
    else
        local set = 0
        for _, pt in ipairs(chap.pts) do if pt.set then set = set + 1 end end
        chapHead:SetText(string.format("%s  |cff999999(%s, карта %s)|r", chap.title or chap.id, chap.team == "horde" and "Орда" or "Альянс", chap.map or "?"))
        chapState:SetText(string.format("Точек: %d из %d.  Сцена %s: %s.  %s", set, #chap.pts, chap.scene or "?",
            chap.sceneExists and "|cff88ff88есть|r" or "|cffff6060нет|r",
            (chap.stage and chap.stage ~= "") and ("Идёт, этап «" .. chap.stage .. "»") or "Не запущена"))
    end
    for i = 1, CHAP_ROWS do
        local b, pt = ptRows[i], chap.pts[i]
        b.pt = pt
        if pt then
            local mark = pt.set and "|cff88ff88[+]|r" or "|cffff6060[  ]|r"
            local extra = pt.set and ("  |cff999999" .. (pt.dist ~= "" and (pt.dist .. " м, ") or "") .. "r " .. pt.r .. "|r") or ""
            b.text:SetText(mark .. " " .. pt.name .. " — " .. pt.desc .. extra)
            if pt.name == chap.sel then b.bg:Show() else b.bg:Hide() end
            b:Show()
        else
            b:Hide()
        end
    end
    scnText:SetText(chap.scene and (chap.scene .. (chap.sceneExists and " (есть)" or " (ещё нет — «Открыть» создаст)")) or "")
    bOpenScene:SetText(chap.sceneExists and "Открыть сцену" or "Создать сцену")
    Fill(npcBtns, chap.npcs, function(v) return v.desc end)
    local extra = {}
    for id in pairs(chap.scenes) do extra[#extra + 1] = id end
    table.sort(extra)
    Fill(scnBtns, extra, function(id) return (chap.scenes[id] and "Доп. сцена: " or "Создать: ") .. id end)
    if ptDelArmed then ptDelArmed = false; bPtDel:SetText("Удалить") end
end

------------------------------------------------------------------------
-- Вкладка «Путь»
------------------------------------------------------------------------
cur = pRoute
local ROUTE_ROWS = 24
local routeRows = {}
local RefreshRoute
local routeHead = Label("Все места по порядку сюжета. Клик — выбрать, двойной клик или «Перейти» — перенестись.", 22, -6)
routeHead:SetWidth(336)
route.head = routeHead
routeHead:SetJustifyH("LEFT")
local function RouteGo(i)
    if not route.items[i] then return end
    route.sel = i
    Send(".route go " .. i)
    RefreshRoute()
end
for i = 1, ROUTE_ROWS do
    routeRows[i] = ListRow(pRoute, 22, -32 - (i - 1) * 19, function(self)
        if not self.idx then return end
        if route.sel == self.idx then RouteGo(self.idx) else route.sel = self.idx; RefreshRoute() end
    end)
end
local routeY = -32 - ROUTE_ROWS * 19 - 6
Btn("Выше", 60, 20, routeY, function() route.offset = math.max(0, route.offset - ROUTE_ROWS); RefreshRoute() end)
Btn("Ниже", 60, 82, routeY, function()
    if route.offset + ROUTE_ROWS < #route.items then route.offset = route.offset + ROUTE_ROWS end
    RefreshRoute()
end)
Btn("Обновить", 80, 278, routeY, function() Send(".route") end)
local routeNow = Label("", 22, routeY - 30, "GameFontHighlight")
routeNow:SetWidth(336)
routeNow:SetJustifyH("LEFT")
local function Step(dir)
    local i = (route.cur > 0 and route.cur or route.sel) + dir
    while route.items[i] and not route.items[i].canGo do i = i + dir end
    if route.items[i] then
        route.offset = math.floor((i - 1) / ROUTE_ROWS) * ROUTE_ROWS
        RouteGo(i)
    end
end
Btn("<< Назад", 100, 20, routeY - 54, function() Step(-1) end)
Btn("Перейти", 100, 134, routeY - 54, function() if route.sel > 0 then RouteGo(route.sel) end end)
Btn("Далее >>", 100, 248, routeY - 54, function() Step(1) end)

RefreshRoute = function()
    for i = 1, ROUTE_ROWS do
        local b = routeRows[i]
        local idx = route.offset + i
        local it = route.items[idx]
        b.idx = it and idx or nil
        if it then
            local head = (idx == 1 or route.items[idx - 1].section ~= it.section) and ("|cffffd100" .. it.section .. "|r · ") or "    "
            local tail = it.ok and ("  |cff999999" .. it.map .. "|r") or ("  |cffff6060" .. it.note .. "|r")
            local here = (idx == route.cur) and "|cff88ff88> |r" or ""
            b.text:SetText(here .. idx .. ". " .. head .. it.title .. tail)
            if idx == route.sel then b.bg:Show() else b.bg:Hide() end
            b:Show()
        else
            b:Hide()
        end
    end
    local c = route.items[route.cur]
    routeNow:SetText(c and ("Сейчас: " .. route.cur .. ". " .. c.section .. " · " .. c.title) or "Нажми «Далее», чтобы начать с первого места")
end

------------------------------------------------------------------------
-- Разбор ответа сервера: строки [SCN]... (разделитель ~)
------------------------------------------------------------------------
local function Split(s)
    local out = {}
    for part in (s .. "~"):gmatch("([^~]*)~") do table.insert(out, part) end
    return out
end

local function OnScn(line)
    local p = Split(line)
    local kind = p[1]
    if kind == "none" then
        state.id = nil; state.rows = {}; state.selKind = ""; state.selI = 0
        Refresh()
    elseif kind == "begin" then
        state.pending = {}
        state.id, state.map = p[2], p[3]
        state.npcs, state.objs = tonumber(p[4]) or 0, tonumber(p[5]) or 0
        state.selKind, state.selI = p[6] or "", tonumber(p[7]) or 0
    elseif kind == "npc" then
        table.insert(state.pending, { kind = "npc", i = tonumber(p[2]), entry = p[3], tag = p[4] or "",
            display = p[5] or "", scale = p[6] or "1", emote = p[7] or "0", dist = p[8] or "?",
            name = p[9] or "", cast = p[10] or "0", castTarget = p[11] or "soul", castEvery = p[12] or "0" })
    elseif kind == "obj" then
        table.insert(state.pending, { kind = "obj", i = tonumber(p[2]), entry = p[3], dist = p[4] or "?" })
    elseif kind == "end" then
        state.rows = state.pending
        state.pending = {}
        if offset >= #state.rows then offset = 0 end
        Refresh()
    elseif kind == "pos" then
        lastPos = { map = p[2], x = p[3], y = p[4], z = p[5], o = p[6], zone = p[7] }
        ShowPos()
    elseif kind == "tele" then
        table.insert(telesPending, { name = p[2], map = p[3], mapName = p[4] or "" })
    elseif kind == "teles" then
        teles = telesPending
        telesPending = {}
        teleOffset = 0
        RefreshTele()
    elseif kind == "rt" then
        table.insert(route.pending, { section = p[3], title = p[4], map = p[5] or "", ok = p[6] == "1", canGo = p[7] == "1", note = p[8] or "" })
    elseif kind == "rtend" then
        route.waiting = false
        routeHead:SetText("Все места по порядку сюжета. Клик — выбрать, двойной клик или «Перейти» — перенестись.")
        route.items, route.pending = route.pending, {}
        if route.offset >= #route.items then route.offset = 0 end
        RefreshRoute()
    elseif kind == "rtcur" then
        route.cur = tonumber(p[2]) or 0
        if DB then DB.routeCur = route.cur end
        RefreshRoute()
    elseif kind == "chl" then
        table.insert(chap.listPending, { id = p[2], title = p[3], team = p[4], level = tonumber(p[5]) })
    elseif kind == "chlend" then
        chap.waiting = false
        chap.list, chap.listPending = chap.listPending, {}
        RefreshChap()
    elseif kind == "chnone" then
        chap.id = nil; chap.pts = {}; chap.npcs = {}; chap.scenes = {}; chap.stages = {}
        RefreshChap()
    elseif kind == "chap" then
        chap.id, chap.title, chap.team, chap.map, chap.scene = p[2], p[3], p[4], p[5], p[6]
        chap.sceneExists, chap.stage = p[7] == "1", p[8]
        chap.ptsPending, chap.npcsPending, chap.scenesPending = {}, {}, {}
    elseif kind == "cpt" and chap.ptsPending then
        table.insert(chap.ptsPending, { name = p[2], set = p[3] == "1", desc = p[4] or "", dist = p[5] or "", r = p[6] or "" })
    elseif kind == "cnpc" and chap.npcsPending then
        table.insert(chap.npcsPending, { tag = p[2], entry = p[3], desc = p[4] or p[2] })
    elseif kind == "cscn" and chap.scenesPending then
        chap.scenesPending[p[2]] = p[3] == "1"
    elseif kind == "chend" then
        chap.pts, chap.npcs, chap.scenes = chap.ptsPending or {}, chap.npcsPending or {}, chap.scenesPending or {}
        chap.ptsPending, chap.npcsPending, chap.scenesPending = nil, nil, nil
        chap.stages = {}
        for st in (p[2] or ""):gmatch("[^,]+") do table.insert(chap.stages, st) end
        if DB then DB.chapter = chap.id end
        RefreshChap()
    elseif kind == "file" then
        table.insert(filesPending, { id = p[2], map = p[3], npcs = p[4], objs = p[5] })
    elseif kind == "files" then
        files = filesPending
        filesPending = {}
        if fileOffset >= #files then fileOffset = 0 end
        RefreshFiles()
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_SYSTEM")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        ChroniclesEditorDB = ChroniclesEditorDB or {}
        DB = ChroniclesEditorDB
        if DB.scene then eScene:SetText(DB.scene) end
        if DB.chapter then chap.id = DB.chapter end
        if DB.routeCur then route.cur = DB.routeCur; route.sel = DB.routeCur end
        if DB.pos then
            f:ClearAllPoints()
            f:SetPoint(DB.pos[1], UIParent, DB.pos[2], DB.pos[3], DB.pos[4])
        end
    elseif event == "CHAT_MSG_SYSTEM" and type(arg1) == "string" and arg1:sub(1, 5) == "[SCN]" then
        OnScn(arg1:sub(6))
    end
end)

-- Служебные строки не показываем в чате
ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(self, event, msg)
    if type(msg) == "string" and msg:sub(1, 5) == "[SCN]" then return true end
    return false
end)

f:SetScript("OnShow", function() ShowTab((DB and DB.tab) or "route") end)
f:SetScript("OnHide", function() if DB then DB.scene = Val(eScene) end end)

SLASH_CHRONICLESEDITOR1 = "/builder"
SLASH_CHRONICLESEDITOR2 = "/sb"
SlashCmdList["CHRONICLESEDITOR"] = function()
    if f:IsShown() then f:Hide() else f:Show() end
end

Refresh()
RefreshFiles()
RefreshTele()
RefreshChap()
RefreshRoute()
