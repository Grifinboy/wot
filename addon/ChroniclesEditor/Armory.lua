--[[
  Хроники Азерота — «Армори»: справочник под рукой (WoW 3.3.5a, только для GM).
  Поиск предметов, заклинаний и аур, NPC и объектов по названию. Ищет сервер штатными командами
  .lookup item / spell / creature / object; аддон ловит ответы в чате (прячет их) и строит список.
  Иконки и подсказки — из клиента. Открыть: /arm (или кнопка «Армори» в билдере /sb).

  С найденным:
    предмет    — примерить (окно примерки), выдать себе, дать в руки выбранному NPC сцены
    заклинание — скастовать самому, повесить ауру на цель / снять, показать кастом NPC сцены,
                 сохранить NPC сцены как постоянную ауру или повторяющийся каст
    NPC/объект — поставить в сцену
  ★ — избранное (сохраняется между сессиями).
]]

local ROWS = 16
local KINDS = {
    { key = "item",   title = "Предметы",   cmd = "item",     link = "item" },
    { key = "spell",  title = "Заклинания", cmd = "spell",    link = "spell" },
    { key = "npc",    title = "NPC",        cmd = "creature", link = "creature_entry" },
    { key = "object", title = "Объекты",    cmd = "object",   link = "gameobject_entry" },
    { key = "fav",    title = "Избранное" },
}
local KIND = {}
for _, k in ipairs(KINDS) do KIND[k.key] = k end
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local A = { kind = "item", results = {}, offset = 0, sel = nil, capture = nil }

local function Send(cmd) SendChatMessage(cmd, "SAY") end
local function DB()
    ChroniclesEditorDB = ChroniclesEditorDB or {}
    ChroniclesEditorDB.fav = ChroniclesEditorDB.fav or {}
    return ChroniclesEditorDB
end
local function Say(text) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100[Армори]|r " .. text) end

local function Icon(kind, id)
    if kind == "spell" then return select(3, GetSpellInfo(id)) or QUESTION end
    if kind == "item" then
        return (GetItemIcon and GetItemIcon(id)) or select(10, GetItemInfo(id)) or QUESTION
    end
    if kind == "npc" then return "Interface\\Icons\\Ability_Hunter_BeastCall" end
    return "Interface\\Icons\\INV_Misc_Gear_01"
end

local function FavKey(r) return r.kind .. ":" .. r.id end
local function IsFav(r) return DB().fav[FavKey(r)] ~= nil end
local function ToggleFav(r)
    local fav = DB().fav
    if fav[FavKey(r)] then fav[FavKey(r)] = nil
    else fav[FavKey(r)] = { kind = r.kind, id = r.id, name = r.name, tag = r.tag } end
end

------------------------------------------------------------------------
-- Окно
------------------------------------------------------------------------
local f = CreateFrame("Frame", "ChroniclesArmoryFrame", UIParent)
f:SetWidth(400)
f:SetHeight(625)
f:SetPoint("CENTER", UIParent, "CENTER", -120, 0)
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
    local point, _, rel, x, y = self:GetPoint()
    DB().armoryPos = { point, rel, x, y }
end)
f:Hide()
tinsert(UISpecialFrames, "ChroniclesArmoryFrame")

local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
title:SetPoint("TOP", f, "TOP", 0, -18)
title:SetText("Хроники: армори")

local function Btn(text, w, x, y, onClick)
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetWidth(w)
    b:SetHeight(22)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end
local function Label(text, x, y, font)
    local l = f:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
    l:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
    l:SetText(text)
    return l
end

local Refresh, Search

-- Вкладки видов
local kindBtns = {}
for i, k in ipairs(KINDS) do
    kindBtns[k.key] = Btn(k.title, 72, 18 + (i - 1) * 73, -40, function()
        A.kind, A.sel, A.offset = k.key, nil, 0
        if k.key == "fav" then
            A.results = {}
            for _, v in pairs(DB().fav) do A.results[#A.results + 1] = v end
            table.sort(A.results, function(a, b) return a.kind == b.kind and a.name < b.name or a.kind < b.kind end)
        else
            A.results = {}
        end
        Refresh()
    end)
end

-- Поиск
local edit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
edit:SetWidth(270)
edit:SetHeight(20)
edit:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -70)
edit:SetAutoFocus(false)
edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); Search() end)
edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
Btn("Найти", 80, 302, -69, function() edit:ClearFocus(); Search() end)
local status = Label("", 22, -96)
status:SetWidth(356)
status:SetJustifyH("LEFT")

-- Список
local rows = {}
for i = 1, ROWS do
    local b = CreateFrame("Button", nil, f)
    b:SetWidth(330)
    b:SetHeight(20)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -112 - (i - 1) * 21)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    bg:SetTexture(1, 0.82, 0, 0.25)
    bg:Hide()
    b.bg = bg
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetWidth(18)
    ic:SetHeight(18)
    ic:SetPoint("LEFT", b, "LEFT", 1, 0)
    b.icon = ic
    local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t:SetPoint("LEFT", ic, "RIGHT", 4, 0)
    t:SetWidth(300)
    t:SetJustifyH("LEFT")
    b.text = t
    b:SetScript("OnClick", function(self)
        if self.r then A.sel = self.r; Refresh() end
    end)
    b:SetScript("OnEnter", function(self)
        local r = self.r
        if not r or (r.kind ~= "item" and r.kind ~= "spell") then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(r.kind .. ":" .. r.id)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local star = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    star:SetWidth(26)
    star:SetHeight(20)
    star:SetPoint("LEFT", b, "RIGHT", 4, 0)
    star:SetScript("OnClick", function() if b.r then ToggleFav(b.r); Refresh() end end)
    b.star = star
    rows[i] = b
end
Btn("Выше", 70, 20, -452, function() A.offset = math.max(0, A.offset - ROWS); Refresh() end)
Btn("Ниже", 70, 94, -452, function()
    if A.offset + ROWS < #A.results then A.offset = A.offset + ROWS; Refresh() end
end)
local pageText = Label("", 172, -458)

-- Выбранное и действия
local selText = Label("", 22, -482, "GameFontNormal")
selText:SetWidth(356)
selText:SetJustifyH("LEFT")

local actions = {} -- пул кнопок действий, перестраивается под вид выбранного
for i = 1, 8 do
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
    actions[i] = Btn("", 118, 18 + col * 121, -502 - row * 24, nil)
    actions[i]:Hide()
end

local function Id() return A.sel and A.sel.id end

local function TryOn(id)
    local link = select(2, GetItemInfo(id))
    if link then DressUpItemLink(link)
    else Say("предмет ещё не загружен клиентом — нажми «Примерить» ещё раз через секунду") end
end

local ACTIONS = {
    item = {
        { "Примерить",       function(id) TryOn(id) end },
        { "Выдать себе",     function(id) Send(".additem " .. id) end },
        { "NPC: правая рука", function(id) Send(".scene equip main " .. id) end },
        { "NPC: левая рука", function(id) Send(".scene equip off " .. id) end },
        { "NPC: дальний бой", function(id) Send(".scene equip ranged " .. id) end },
        { "id в чат",        function(id) ChatFrame_OpenChat(tostring(id)) end },
    },
    spell = {
        { "Скастовать самому", function(id) Send(".cast " .. id) end },
        { "Аура на цель",    function(id) Send(".aura " .. id) end },
        { "Снять ауру",      function(id) Send(".unaura " .. id) end },
        { "NPC: показать",   function(id) Send(".scene show " .. id) end },
        { "NPC: аура в сцену", function(id) Send(".scene aura " .. id) end },
        { "NPC: каст в сцену", function(id) Send(".scene cast " .. id .. " self") end },
        { "Маяк глав: сияние", function(id) Send(".chapter beacon " .. id) end },
        { "id в чат",        function(id) ChatFrame_OpenChat(tostring(id)) end },
    },
    npc = {
        { "Поставить в сцену", function(id) Send(".scene npc " .. id) end },
        { "Временно рядом",  function(id) Send(".npc add temp " .. id) end },
        { "id в чат",        function(id) ChatFrame_OpenChat(tostring(id)) end },
    },
    object = {
        { "Поставить в сцену", function(id) Send(".scene obj " .. id) end },
        { "Временно рядом",  function(id) Send(".gobject add temp " .. id) end },
        { "id в чат",        function(id) ChatFrame_OpenChat(tostring(id)) end },
    },
}

local hint = Label("«NPC: …» — для NPC, выбранного в редакторе сцен (/sb → «Редактор»). «Аура на цель» — на того, кто у тебя в цели, иначе на тебя.", 22, -580)
hint:SetWidth(356)
hint:SetJustifyH("LEFT")

Refresh = function()
    for key, b in pairs(kindBtns) do
        b:SetText(key == A.kind and ("|cffffffff" .. KIND[key].title .. "|r") or KIND[key].title)
    end
    for i, b in ipairs(rows) do
        local r = A.results[A.offset + i]
        b.r = r
        if r then
            if r.kind == "item" and not GetItemInfo(r.id) then A.iconRefresh = A.iconRefresh or 2 end
            b.icon:SetTexture(Icon(r.kind, r.id))
            b.text:SetText(string.format("|cff999999%d|r  %s%s", r.id, r.name,
                (r.tag and r.tag ~= "") and ("  |cff88aaff" .. r.tag .. "|r") or ""))
            b.star:SetText(IsFav(r) and "|cffffd100*|r" or "+")
            if A.sel == r then b.bg:Show() else b.bg:Hide() end
            b:Show(); b.star:Show()
        else
            b:Hide(); b.star:Hide()
        end
    end
    local pages = math.max(1, math.ceil(#A.results / ROWS))
    pageText:SetText(string.format("стр. %d из %d, всего %d", math.floor(A.offset / ROWS) + 1, pages, #A.results))
    local list = A.sel and ACTIONS[A.sel.kind] or {}
    selText:SetText(A.sel and (A.sel.name .. "  |cff999999(" .. A.sel.id .. ")|r") or "|cff999999Выбери строку в списке|r")
    for i, b in ipairs(actions) do
        local a = list[i]
        if a then
            b:SetText(a[1])
            b:SetScript("OnClick", function() if Id() then a[2](Id()) end end)
            b:Show()
        else
            b:Hide()
        end
    end
end

------------------------------------------------------------------------
-- Поиск через .lookup и разбор ответов
------------------------------------------------------------------------
local CAPTURE_SEC = 3

Search = function()
    local k = KIND[A.kind]
    if not k or not k.cmd then A.kind = "item"; k = KIND.item end
    local text = (edit:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then status:SetText("|cffff6060Введи часть названия|r") return end
    A.results, A.sel, A.offset = {}, nil, 0
    A.capture = { kind = k.key, link = k.link, left = CAPTURE_SEC }
    status:SetText("Ищу «" .. text .. "»…")
    Send(".lookup " .. k.cmd .. " " .. text)
    Refresh()
end

-- Окно ответа: пока идут строки, продлеваем; потом подводим итог
local tick = CreateFrame("Frame")
tick:SetScript("OnUpdate", function(_, elapsed)
    if A.iconRefresh then
        A.iconRefresh = A.iconRefresh - elapsed
        if A.iconRefresh <= 0 then A.iconRefresh = nil; Refresh() end
    end
    local c = A.capture
    if not c then return end
    c.left = c.left - elapsed
    if c.left <= 0 then
        A.capture = nil
        status:SetText(#A.results > 0 and ("Найдено: " .. #A.results) or "|cffff6060Ничего не найдено|r")
        if c.kind == "item" then A.iconRefresh = 1.5 end -- иконки предметов клиент догружает с сервера
        Refresh()
    end
end)

-- Строка ответа .lookup: «id - |c…|H<тип>:<id>…|h[Название]|h|r [метки]»
local function Parse(msg)
    local c = A.capture
    if not c then return false end
    local ltype, id, name, rest = msg:match("|H([%w_]+):(%d+)[^|]*|h%[(.-)%]|h|r(.*)$")
    if not ltype or ltype ~= c.link then return false end
    name = name:gsub(" %a%a%u%u$", "") -- у заклинаний сервер дописывает язык: «… ruRU»
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    A.results[#A.results + 1] = { kind = c.kind, id = tonumber(id), name = name, tag = rest }
    c.left = 0.6 -- ждём следующие строки ещё немного
    return true
end

ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(self, event, msg)
    if A.capture and type(msg) == "string" and msg:find("|H", 1, true) then
        -- фильтр вызывается для каждого окна чата; разбираем одну строку один раз
        if A.lastMsg == msg and A.lastAt == GetTime() then return true end
        if Parse(msg) then A.lastMsg, A.lastAt = msg, GetTime(); Refresh(); return true end
    end
    return false
end)

------------------------------------------------------------------------
-- Открытие
------------------------------------------------------------------------
f:SetScript("OnShow", function()
    local pos = DB().armoryPos
    if pos and not A.placed then
        A.placed = true
        f:ClearAllPoints()
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    end
    Refresh()
end)

SLASH_CHRONICLESARMORY1 = "/arm"
SLASH_CHRONICLESARMORY2 = "/armory"
SlashCmdList["CHRONICLESARMORY"] = function(msg)
    if msg and msg ~= "" then
        f:Show(); edit:SetText(msg); Search()
    elseif f:IsShown() then f:Hide() else f:Show() end
end

Refresh()
