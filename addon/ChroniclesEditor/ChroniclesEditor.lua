--[[
  Хроники Азерота — билдер сцен (WoW 3.3.5a, только для GM).
  Кнопки отправляют серверу команды .scene ... / .prologue ..., а список строится по служебным
  ответам сервера [SCN]... (они спрятаны из чата). Открыть / закрыть: /builder (или /sb)

  Вкладки:
    «Сцены»    — сохранённые сцены: телепорт, показ, перенос сюда, копия, удаление, запуск пролога
    «Редактор» — расстановка: NPC, круг, имя, каст, модель, размер, анимация, сдвиг
]]

local ADDON = "ChroniclesEditor"
local DB -- ChroniclesEditorDB (сохраняется между сессиями)

local state = { id = nil, map = nil, npcs = 0, objs = 0, selKind = "", selI = 0, rows = {}, pending = {} }
local files, filesPending, fileSel = {}, {}, nil
local offset, fileOffset = 0, 0
local ROWS, FILE_ROWS = 9, 10

------------------------------------------------------------------------
-- Связь с сервером
------------------------------------------------------------------------
local function Send(cmd) SendChatMessage(cmd, "SAY") end
local function Scene(cmd) Send(".scene " .. cmd) end
local function Do(cmd) Scene(cmd); Scene("dump") end -- действие + обновить список

------------------------------------------------------------------------
-- Окно и вкладки
------------------------------------------------------------------------
local f = CreateFrame("Frame", "ChroniclesEditorFrame", UIParent)
f:SetWidth(380)
f:SetHeight(760)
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
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
title:SetPoint("TOP", f, "TOP", 0, -18)
title:SetText("Хроники: билдер сцен")

local function Page()
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -62)
    p:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    p:Hide()
    return p
end
local pScenes, pEdit = Page(), Page()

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

local tabScenes, tabEdit
local function ShowTab(name)
    if name == "scenes" then pScenes:Show(); pEdit:Hide() else pEdit:Show(); pScenes:Hide() end
    tabScenes:SetText(name == "scenes" and "|cffffffff[ Сцены ]|r" or "Сцены")
    tabEdit:SetText(name == "edit" and "|cffffffff[ Редактор ]|r" or "Редактор")
    if DB then DB.tab = name end
    if name == "scenes" then Scene("ls") else Scene("dump") end
end
tabScenes = Btn("Сцены", 160, 22, -36, function() ShowTab("scenes") end, f)
tabEdit = Btn("Редактор", 160, 196, -36, function() ShowTab("edit") end, f)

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

f:SetScript("OnShow", function() ShowTab((DB and DB.tab) or "scenes") end)
f:SetScript("OnHide", function() if DB then DB.scene = Val(eScene) end end)

SLASH_CHRONICLESEDITOR1 = "/builder"
SLASH_CHRONICLESEDITOR2 = "/sb"
SlashCmdList["CHRONICLESEDITOR"] = function()
    if f:IsShown() then f:Hide() else f:Show() end
end

Refresh()
RefreshFiles()
