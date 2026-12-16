--[[
  Хроники Азерота — «Армори»: справочник под рукой (WoW 3.3.5a, только для GM).
  Поиск предметов, заклинаний и аур, NPC и объектов по названию. Ищет сервер штатными командами
  .lookup item / spell / creature / object; аддон ловит ответы в чате (прячет их) и строит список.
  Иконки и подсказки — из клиента. Открыть: /arm (или кнопка «Армори» в билдере /sb).

  Окно оформлено как билдер v0.9 (окно достижений): вкладки видов сверху, слева список с иконками
  (крутится колесом), справа просмотр выбранного: 3D-модель NPC, предмет на твоём персонаже,
  крупная иконка заклинания или объекта, и действия столбиком.

  С найденным:
    предмет    — примерить (окно примерки), выдать себе, дать в руки выбранному NPC сцены
    заклинание — скастовать самому, повесить ауру на цель / снять, показать кастом NPC сцены,
                 сохранить NPC сцены как постоянную ауру или повторяющийся каст
    NPC/объект — поставить в сцену
  ★ — избранное (сохраняется между сессиями).

  Режим выбора для билдера:
    ChroniclesArmory_Pick(kind, callback[, prompt])
      kind     — "npc" | "object" | "spell" | "item"
      callback — function(id, name): вызывается, когда GM выбрал строку («Выбрать» или двойной клик)
      prompt   — текст в шапке, по умолчанию «Выбери NPC» и т. п.
    Окно открывается на нужном виде, после выбора закрывается. Закрытие окна — отмена (callback не вызывается).
]]

local ROWS = 15
local ROW_H = 22
local W, H = 640, 520
local KINDS = {
    { key = "item",   title = "Предметы",   cmd = "item",     link = "item",             pick = "Выбери предмет" },
    { key = "spell",  title = "Заклинания", cmd = "spell",    link = "spell",            pick = "Выбери заклинание" },
    { key = "npc",    title = "NPC",        cmd = "creature", link = "creature_entry",   pick = "Выбери NPC" },
    { key = "object", title = "Объекты",    cmd = "object",   link = "gameobject_entry", pick = "Выбери объект" },
    { key = "fav",    title = "Избранное" },
}
local KIND = {}
for _, k in ipairs(KINDS) do KIND[k.key] = k end
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

-- results по видам: переключение вкладки не теряет прошлый поиск
local A = { kind = "item", byKind = {}, results = {}, offset = 0, sel = nil, capture = nil, pick = nil }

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
-- Окно в оформлении окна достижений (как билдер v0.9)
------------------------------------------------------------------------
local AF = "Interface\\AchievementFrame\\"
local PANEL = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local f = CreateFrame("Frame", "ChroniclesArmoryFrame", UIParent)
f:SetWidth(W)
f:SetHeight(H)
f:SetPoint("CENTER", UIParent, "CENTER", -160, 0)
f:SetFrameStrata("DIALOG")
f:SetToplevel(true)

local function Tex(parent, layer, file, w, h, point, x, y, l, r, t, b)
    local tx = parent:CreateTexture(nil, layer)
    tx:SetTexture(file)
    if w then tx:SetWidth(w) end
    if h then tx:SetHeight(h) end
    if point then tx:SetPoint(point, parent, point, x or 0, y or 0) end
    if l then tx:SetTexCoord(l, r, t, b) end
    return tx
end
do
    f:SetBackdrop({ edgeFile = AF .. "UI-Achievement-WoodBorder", tile = true, tileSize = 32, edgeSize = 64,
        insets = { left = 5, right = 5, top = 5, bottom = 5 } })
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\TutorialFrame\\TutorialFrameBackground")
    bg:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -16)
    bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)
    Tex(f, "ARTWORK", AF .. "UI-Achievement-MetalBorder-Left", 16, H - 64, "LEFT", 14, 0, 0, 1, 0, .87)
    Tex(f, "ARTWORK", AF .. "UI-Achievement-MetalBorder-Left", 16, H - 64, "RIGHT", -13, 0, 1, 0, .87, 0)
    local top = Tex(f, "ARTWORK", AF .. "UI-Achievement-MetalBorder-Top", nil, 16, nil, nil, nil, .87, 0, 0, 1)
    top:SetPoint("TOPLEFT", f, "TOPLEFT", 28, -12); top:SetPoint("TOPRIGHT", f, "TOPRIGHT", -28, -12)
    local bot = Tex(f, "ARTWORK", AF .. "UI-Achievement-MetalBorder-Top", nil, 16, nil, nil, nil, 0, .87, 1, 0)
    bot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 28, 13); bot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -28, 13)
    Tex(f, "OVERLAY", AF .. "UI-Achievement-MetalBorder-Joint", 32, 32, "TOPLEFT", 9, -7, 1, 0, 1, 0)
    Tex(f, "OVERLAY", AF .. "UI-Achievement-MetalBorder-Joint", 32, 32, "TOPRIGHT", -8, -7, 0, 1, 1, 0)
    Tex(f, "OVERLAY", AF .. "UI-Achievement-MetalBorder-Joint", 32, 32, "BOTTOMLEFT", 9, 8, 1, 0, 0, 1)
    Tex(f, "OVERLAY", AF .. "UI-Achievement-MetalBorder-Joint", 32, 32, "BOTTOMRIGHT", -8, 8, 0, 1, 0, 1)
    Tex(f, "OVERLAY", AF .. "UI-Achievement-WoodBorder-Corner", 64, 64, "TOPLEFT", 4, -2, 0, 1, 0, 1)
    Tex(f, "OVERLAY", AF .. "UI-Achievement-WoodBorder-Corner", 64, 64, "TOPRIGHT", -4, -2, 1, 0, 0, 1)
    Tex(f, "OVERLAY", AF .. "UI-Achievement-WoodBorder-Corner", 64, 64, "BOTTOMLEFT", 4, 3, 0, 1, 1, 0)
    Tex(f, "OVERLAY", AF .. "UI-Achievement-WoodBorder-Corner", 64, 64, "BOTTOMRIGHT", -4, 3, 1, 0, 1, 0)
end

f:EnableMouse(true)
f:SetMovable(true)
f:SetClampedToScreen(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    DB().armoryPos = { point, rel, x, y }
end)
f:Hide()
tinsert(UISpecialFrames, "ChroniclesArmoryFrame")

local banner = f:CreateTexture(nil, "OVERLAY")
banner:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
banner:SetWidth(300); banner:SetHeight(64)
banner:SetPoint("TOP", f, "TOP", 0, 12)
local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", f, "TOP", 0, -1)

local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

local function Btn(parent, text, w, x, y, onClick, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(w)
    b:SetHeight(h or 22)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end
local function Label(parent, text, x, y, font, width)
    local l = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
    l:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    l:SetText(text)
    if width then l:SetWidth(width); l:SetJustifyH("LEFT") end
    return l
end

local Refresh, Search, ShowKind

------------------------------------------------------------------------
-- Вкладки видов (TabButtonTemplate, как вкладки окна помощи/гильдии)
------------------------------------------------------------------------
local tabs = {}
local tabX = 26
for i, k in ipairs(KINDS) do
    local t = CreateFrame("Button", "ChroniclesArmoryTab" .. i, f, "TabButtonTemplate")
    t:SetText(k.title)
    PanelTemplates_TabResize(t, 0)
    t:SetPoint("TOPLEFT", f, "TOPLEFT", tabX, -30)
    tabX = tabX + t:GetWidth() - 6
    t:SetScript("OnClick", function() ShowKind(k.key) end)
    t.key = k.key
    tabs[#tabs + 1] = t
end

------------------------------------------------------------------------
-- Слева: поиск и список
------------------------------------------------------------------------
local LX, LW = 24, 330
local left = CreateFrame("Frame", nil, f)
left:SetPoint("TOPLEFT", f, "TOPLEFT", LX, -60)
left:SetWidth(LW)
left:SetHeight(H - 60 - 52)
left:SetBackdrop(PANEL)
left:SetBackdropColor(0, 0, 0, 0.75)
left:SetBackdropBorderColor(0.6, 0.5, 0.3)

local edit = CreateFrame("EditBox", nil, left, "InputBoxTemplate")
edit:SetWidth(LW - 100)
edit:SetHeight(20)
edit:SetPoint("TOPLEFT", left, "TOPLEFT", 14, -8)
edit:SetAutoFocus(false)
edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); Search() end)
edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
Btn(left, "Найти", 76, LW - 86, -7, function() edit:ClearFocus(); Search() end)
local status = Label(left, "", 10, -32, "GameFontDisableSmall", LW - 20)

local rows = {}
local function Pick(r)
    local p = A.pick
    if not p or not r then return end
    A.pick = nil
    f:Hide()
    local ok, err = pcall(p.callback, r.id, r.name)
    if not ok then Say("ошибка выбора: " .. tostring(err)) end
end

for i = 1, ROWS do
    local b = CreateFrame("Button", nil, left)
    b:SetWidth(LW - 42)
    b:SetHeight(ROW_H - 1)
    b:SetPoint("TOPLEFT", left, "TOPLEFT", 6, -48 - (i - 1) * ROW_H)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    bg:SetTexture(AF .. "UI-Achievement-Category-Highlight")
    bg:SetTexCoord(0, 0.6, 0, 0.75)
    bg:SetBlendMode("ADD")
    bg:Hide()
    b.bg = bg
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetWidth(ROW_H - 3)
    ic:SetHeight(ROW_H - 3)
    ic:SetPoint("LEFT", b, "LEFT", 1, 0)
    b.icon = ic
    local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t:SetPoint("LEFT", ic, "RIGHT", 5, 0)
    t:SetWidth(LW - 72)
    t:SetJustifyH("LEFT")
    b.text = t
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function(self)
        if not self.r then return end
        local now = GetTime()
        if A.pick and A.sel == self.r and self.lastClick and now - self.lastClick < 0.4 then
            Pick(self.r) -- двойной клик в режиме выбора
            return
        end
        self.lastClick = now
        A.sel = self.r
        Refresh()
    end)
    b:SetScript("OnEnter", function(self)
        local r = self.r
        if not r or (r.kind ~= "item" and r.kind ~= "spell") then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(r.kind .. ":" .. r.id)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- звёздочка избранного справа от строки
    local star = CreateFrame("Button", nil, left)
    star:SetWidth(20)
    star:SetHeight(20)
    star:SetPoint("LEFT", b, "RIGHT", 4, 0)
    star:SetNormalTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1") -- звезда-метка рейда
    star:SetHighlightTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1", "ADD")
    star:SetScript("OnClick", function() if b.r then ToggleFav(b.r); Refresh() end end)
    star:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(b.r and IsFav(b.r) and "Убрать из избранного" or "В избранное")
        GameTooltip:Show()
    end)
    star:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.star = star
    rows[i] = b
end

local function Scroll(delta)
    local maxOff = math.max(0, #A.results - ROWS)
    A.offset = math.max(0, math.min(maxOff, A.offset - delta * 3))
    Refresh()
end
left:EnableMouseWheel(true)
left:SetScript("OnMouseWheel", function(_, delta) Scroll(delta) end)

local pageText = Label(left, "", 10, -48 - ROWS * ROW_H - 6, "GameFontDisableSmall", LW - 20)

------------------------------------------------------------------------
-- Справа: просмотр и действия
------------------------------------------------------------------------
local RX = LX + LW + 8
local RW = W - RX - 24
local right = CreateFrame("Frame", nil, f)
right:SetPoint("TOPLEFT", f, "TOPLEFT", RX, -60)
right:SetWidth(RW)
right:SetHeight(H - 60 - 52)
right:SetBackdrop(PANEL)
right:SetBackdropColor(0, 0, 0, 0.75)
right:SetBackdropBorderColor(0.6, 0.5, 0.3)

-- Просмотр: 3D-модель NPC / предмет на персонаже / крупная иконка
local PV_H = 170
local pvBg = right:CreateTexture(nil, "BACKGROUND")
pvBg:SetTexture(AF .. "UI-Achievement-Parchment")
pvBg:SetPoint("TOPLEFT", right, "TOPLEFT", 4, -4)
pvBg:SetPoint("TOPRIGHT", right, "TOPRIGHT", -4, -4)
pvBg:SetHeight(PV_H)
pvBg:SetVertexColor(0.35, 0.3, 0.25)

local npcModel = CreateFrame("PlayerModel", nil, right)
npcModel:SetPoint("TOPLEFT", right, "TOPLEFT", 6, -6)
npcModel:SetWidth(RW - 12)
npcModel:SetHeight(PV_H - 4)
npcModel.facing = 0.6
local itemModel = CreateFrame("DressUpModel", nil, right)
itemModel:SetAllPoints(npcModel)
itemModel.facing = 0.6
for _, m in ipairs({ npcModel, itemModel }) do
    m:EnableMouse(true)
    m:SetScript("OnMouseDown", function(self) self.dragX = GetCursorPosition() end)
    m:SetScript("OnMouseUp", function(self) self.dragX = nil end)
    m:SetScript("OnUpdate", function(self)
        if not self.dragX then return end
        local x = GetCursorPosition()
        self.facing = self.facing + (x - self.dragX) * 0.02
        self.dragX = x
        self:SetFacing(self.facing)
    end)
    m:Hide()
end
local bigIcon = right:CreateTexture(nil, "ARTWORK")
bigIcon:SetWidth(64)
bigIcon:SetHeight(64)
bigIcon:SetPoint("TOP", right, "TOP", 0, -6 - (PV_H - 64) / 2)
local pvNote = right:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
pvNote:SetPoint("BOTTOM", pvBg, "BOTTOM", 0, 4)

local selName = Label(right, "", 10, -PV_H - 12, "GameFontNormalLarge", RW - 20)
selName:SetHeight(20)
local selSub = Label(right, "", 10, -PV_H - 34, "GameFontHighlightSmall", RW - 20)

-- Пул кнопок действий столбиком
local ACT_Y = -PV_H - 56
local actions = {}
for i = 1, 8 do
    actions[i] = Btn(right, "", RW - 20, 10, ACT_Y - (i - 1) * 24, nil)
    actions[i]:Hide()
end
local pickBtn = Btn(right, "Выбрать", RW - 20, 10, ACT_Y, nil, 32)
pickBtn:Hide()

local hint = Label(f, "", 26, -(H - 48), "GameFontDisableSmall", W - 52)
hint:SetHeight(28)
hint:SetJustifyV("TOP")
local HINT = "«NPC: …» — для NPC, выбранного в билдере (/sb → «Сцена»). «Аура на цель» — на того, кто у тебя в цели, иначе на тебя. Модель крутится мышью."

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

local shownKey -- что сейчас в просмотре, чтобы не перезагружать модель на каждом Refresh
local function ShowPreview(r)
    local key = r and FavKey(r) or nil
    if key == shownKey and key ~= nil and not (r.kind == "item" and A.itemPending) then return end
    shownKey = key
    npcModel:Hide(); itemModel:Hide(); bigIcon:Hide()
    pvNote:SetText("")
    A.itemPending = nil
    if not r then pvNote:SetText("Выбери строку в списке") return end
    if r.kind == "npc" then
        npcModel:Show()
        npcModel:ClearModel()
        if not pcall(npcModel.SetCreature, npcModel, r.id) then
            npcModel:Hide(); bigIcon:SetTexture(Icon(r.kind, r.id)); bigIcon:Show()
            pvNote:SetText("клиент ещё не знает этого NPC")
        end
        npcModel:SetFacing(npcModel.facing)
    elseif r.kind == "item" then
        local link = select(2, GetItemInfo(r.id))
        local equip = select(9, GetItemInfo(r.id))
        if link and equip and equip ~= "" then
            itemModel:Show()
            itemModel:SetUnit("player")
            pcall(itemModel.Undress, itemModel) -- раздеть, чтобы предмет было видно
            itemModel:TryOn(link)
            itemModel:SetFacing(itemModel.facing)
        else
            bigIcon:SetTexture(Icon(r.kind, r.id)); bigIcon:Show()
            if not link then A.itemPending = true; pvNote:SetText("предмет загружается…") end
        end
    else
        bigIcon:SetTexture(Icon(r.kind, r.id)); bigIcon:Show()
    end
end

Refresh = function()
    local k = KIND[A.kind]
    for _, t in ipairs(tabs) do
        if t.key == A.kind then PanelTemplates_SelectTab(t) else PanelTemplates_DeselectTab(t) end
        -- в режиме выбора другие виды недоступны
        if A.pick and t.key ~= A.kind and t.key ~= "fav" then t:Disable() end
    end
    title:SetText(A.pick and ("|cffffffff" .. A.pick.prompt .. "|r") or "Армори")
    if A.kind == "fav" then edit:Hide() else edit:Show() end
    for i, b in ipairs(rows) do
        local r = A.results[A.offset + i]
        b.r = r
        if r then
            if r.kind == "item" and not GetItemInfo(r.id) then A.iconRefresh = A.iconRefresh or 2 end
            b.icon:SetTexture(Icon(r.kind, r.id))
            b.text:SetText(string.format("%s%s  |cff808080%d|r", r.name,
                (r.tag and r.tag ~= "") and ("  |cff88aaff" .. r.tag .. "|r") or "", r.id))
            local st = b.star:GetNormalTexture()
            st:SetDesaturated(not IsFav(r))
            st:SetAlpha(IsFav(r) and 1 or 0.35)
            if A.sel == r then b.bg:Show() else b.bg:Hide() end
            b:Show(); b.star:Show()
        else
            b:Hide(); b.star:Hide()
        end
    end
    if #A.results > ROWS then
        pageText:SetText(string.format("%d–%d из %d · колесо мыши листает", A.offset + 1,
            math.min(A.offset + ROWS, #A.results), #A.results))
    else
        pageText:SetText(#A.results > 0 and ("всего " .. #A.results) or "")
    end

    local r = A.sel
    ShowPreview(r)
    selName:SetText(r and r.name or "")
    selSub:SetText(r and string.format("|cff808080%s · id %d|r%s", KIND[r.kind] and KIND[r.kind].title or r.kind, r.id,
        (r.tag and r.tag ~= "") and ("  |cff88aaff" .. r.tag .. "|r") or "") or "")

    if A.pick then
        for _, b in ipairs(actions) do b:Hide() end
        pickBtn:SetText(r and ("Выбрать: " .. r.name) or "Выбери строку")
        if r then pickBtn:Enable() else pickBtn:Disable() end
        pickBtn:Show()
        hint:SetText("Найди нужное, выдели строку и нажми «Выбрать» (или двойной клик). Закрыть окно — отмена.")
        return
    end
    pickBtn:Hide()
    hint:SetText(HINT)
    local list = r and ACTIONS[r.kind] or {}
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
    if k and k.key == "fav" and #A.results == 0 then status:SetText("Избранного пока нет: звёздочка у строки добавляет.") end
end

pickBtn:SetScript("OnClick", function() Pick(A.sel) end)

ShowKind = function(key)
    A.byKind[A.kind] = { results = A.results, offset = A.offset, sel = A.sel }
    A.kind = key
    if key == "fav" then
        A.results = {}
        for _, v in pairs(DB().fav) do
            if not A.pick or v.kind == A.pick.kind then A.results[#A.results + 1] = v end
        end
        table.sort(A.results, function(a, b) if a.kind == b.kind then return a.name < b.name end return a.kind < b.kind end)
        A.offset, A.sel = 0, nil
        status:SetText("")
    else
        local saved = A.byKind[key]
        A.results = saved and saved.results or {}
        A.offset = saved and saved.offset or 0
        A.sel = saved and saved.sel or nil
        status:SetText(#A.results > 0 and ("Найдено: " .. #A.results) or "Введи часть названия и нажми Enter")
    end
    Refresh()
end

------------------------------------------------------------------------
-- Поиск через .lookup и разбор ответов
------------------------------------------------------------------------
local CAPTURE_SEC = 3

Search = function()
    local k = KIND[A.kind]
    if not k or not k.cmd then return end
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
        if A.iconRefresh <= 0 then A.iconRefresh = nil; if f:IsShown() then Refresh() end end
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
-- Открытие, режим выбора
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
f:SetScript("OnHide", function()
    if A.pick then A.pick = nil end -- закрыли без выбора — отмена
    shownKey = nil
end)

function ChroniclesArmory_Pick(kind, callback, prompt)
    local k = KIND[kind]
    if not k or not k.cmd or type(callback) ~= "function" then
        Say("ChroniclesArmory_Pick: неизвестный вид «" .. tostring(kind) .. "»")
        return
    end
    if f:IsShown() then f:Hide() end -- сбросить прошлый выбор, если был
    A.pick = { kind = kind, callback = callback, prompt = prompt or k.pick }
    f:Show()
    ShowKind(kind)
    edit:SetFocus()
end

SLASH_CHRONICLESARMORY1 = "/arm"
SLASH_CHRONICLESARMORY2 = "/armory"
SlashCmdList["CHRONICLESARMORY"] = function(msg)
    if msg and msg ~= "" then
        f:Show(); edit:SetText(msg); Search()
    elseif f:IsShown() then f:Hide() else f:Show() end
end

ShowKind("item")
