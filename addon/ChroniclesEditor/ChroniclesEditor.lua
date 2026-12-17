--[[
  Хроники Азерота — «Мастерская»: билдер сцен и глав (WoW 3.3.5a, только для GM).
  Кнопки отправляют серверу команды .scene / .chapter / .route / .tele ..., а списки строятся по
  служебным ответам сервера [SCN]... (они спрятаны из чата). Открыть / закрыть: /builder (или /sb)

  Окно:
    слева  — разделы: Путь, Глава, Сцена, Телепорт, Сервис, Армори, Задания…, Создать NPC…
    сверху — где ты сейчас: глава и этап, открытая сцена, выбранный NPC; масштаб окна A− / A+; свернуть
    снизу  — запуск главы (всегда под рукой) и последний ответ сервера

  Разделы:
    «Путь»     — все места проекта по порядку сюжета: пролог → Шаттрат → главы; «Далее»/«Назад»
    «Глава»    — выбор главы (фракция → глава), точки, сцена главы и её NPC, тест с этапа, союзники
    «Сцена»    — список сцен и элементов слева, свойства выбранного справа, крестовина сдвига
    «Телепорт» — точки телепорта сервера с поиском, свои точки, мои координаты
    «Сервис»   — сброс прогресса, пролог, проверка сервера, перезагрузка сюжетов
  Наведи мышь на кнопку — подсказка, что она делает и какая команда уходит на сервер.
  Списки прокручиваются колесом мыши.
]]

local ADDON = "ChroniclesEditor"
local VERSION = "0.9"
local DB -- ChroniclesEditorDB (сохраняется между сессиями)

-- Размеры окна
local W, H = 860, 580
local SIDE_W = 150          -- ширина меню слева
local CX = SIDE_W + 36      -- где начинается содержимое
local CW = W - CX - 28      -- ширина содержимого
local COL = math.floor((CW - 12) / 2) -- ширина колонки в двухколоночных разделах
local RX = COL + 12                   -- где начинается правая колонка

local state = { id = nil, map = nil, npcs = 0, objs = 0, selKind = "", selI = 0, rows = {}, pending = {} }
local files, filesPending, fileSel = {}, {}, nil
local teles, telesPending = {}, {}
local route = { items = {}, pending = {}, cur = 0, sel = 0 }
local chap = { list = {}, listPending = {}, id = nil, pts = {}, npcs = {}, scenes = {}, stages = {}, sel = nil }

------------------------------------------------------------------------
-- Связь с сервером
------------------------------------------------------------------------
local function Send(cmd) SendChatMessage(cmd, "SAY") end
local function Scene(cmd) Send(".scene " .. cmd) end
-- Что меняет сцену (для звёздочки «не сохранено»), а что нет
local CLEAN = { save = true, edit = true, new = true, stop = true }
local READONLY = { dump = true, pick = true, sel = true, ls = true, ["goto"] = true, play = true, clear = true, where = true, telelist = true }
local function Do(cmd) -- действие + обновить список
    local w = cmd:match("^(%S+)")
    if CLEAN[w] then state.dirty = false elseif not READONLY[w] then state.dirty = true end
    Scene(cmd); Scene("dump")
end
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
-- Окно
------------------------------------------------------------------------
local BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}
local PANEL = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local f = CreateFrame("Frame", "ChroniclesEditorFrame", UIParent)
f:SetWidth(W)
f:SetHeight(H)
f:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
f:SetFrameStrata("DIALOG")

-- Оформление как у окна достижений WoW: деревянная рамка, металлические планки, тёмный фон
local AF = "Interface\\AchievementFrame\\"
local function Tex(parent, layer, file, w, h, point, x, y, l, r, t, b)
    local tx = parent:CreateTexture(nil, layer)
    tx:SetTexture(file)
    if w then tx:SetWidth(w) end
    if h then tx:SetHeight(h) end
    if point then tx:SetPoint(point, parent, point, x or 0, y or 0) end
    if l then tx:SetTexCoord(l, r, t, b) end
    return tx
end
local function Skin(fr, w, h)
    fr:SetBackdrop({ edgeFile = AF .. "UI-Achievement-WoodBorder", tile = true, tileSize = 32, edgeSize = 64,
        insets = { left = 5, right = 5, top = 5, bottom = 5 } })
    local bg = fr:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\TutorialFrame\\TutorialFrameBackground")
    bg:SetPoint("TOPLEFT", fr, "TOPLEFT", 16, -16)
    bg:SetPoint("BOTTOMRIGHT", fr, "BOTTOMRIGHT", -16, 16)
    Tex(fr, "ARTWORK", AF .. "UI-Achievement-MetalBorder-Left", 16, h - 64, "LEFT", 14, 0, 0, 1, 0, .87)
    Tex(fr, "ARTWORK", AF .. "UI-Achievement-MetalBorder-Left", 16, h - 64, "RIGHT", -13, 0, 1, 0, .87, 0)
    local top = Tex(fr, "ARTWORK", AF .. "UI-Achievement-MetalBorder-Top", nil, 16, nil, nil, nil, .87, 0, 0, 1)
    top:SetPoint("TOPLEFT", fr, "TOPLEFT", 28, -12); top:SetPoint("TOPRIGHT", fr, "TOPRIGHT", -28, -12)
    local bot = Tex(fr, "ARTWORK", AF .. "UI-Achievement-MetalBorder-Top", nil, 16, nil, nil, nil, 0, .87, 1, 0)
    bot:SetPoint("BOTTOMLEFT", fr, "BOTTOMLEFT", 28, 13); bot:SetPoint("BOTTOMRIGHT", fr, "BOTTOMRIGHT", -28, 13)
    Tex(fr, "OVERLAY", AF .. "UI-Achievement-MetalBorder-Joint", 32, 32, "TOPLEFT", 9, -7, 1, 0, 1, 0)
    Tex(fr, "OVERLAY", AF .. "UI-Achievement-MetalBorder-Joint", 32, 32, "TOPRIGHT", -8, -7, 0, 1, 1, 0)
    Tex(fr, "OVERLAY", AF .. "UI-Achievement-MetalBorder-Joint", 32, 32, "BOTTOMLEFT", 9, 8, 1, 0, 0, 1)
    Tex(fr, "OVERLAY", AF .. "UI-Achievement-MetalBorder-Joint", 32, 32, "BOTTOMRIGHT", -8, 8, 0, 1, 0, 1)
    Tex(fr, "OVERLAY", AF .. "UI-Achievement-WoodBorder-Corner", 64, 64, "TOPLEFT", 4, -2, 0, 1, 0, 1)
    Tex(fr, "OVERLAY", AF .. "UI-Achievement-WoodBorder-Corner", 64, 64, "TOPRIGHT", -4, -2, 1, 0, 0, 1)
    Tex(fr, "OVERLAY", AF .. "UI-Achievement-WoodBorder-Corner", 64, 64, "BOTTOMLEFT", 4, 3, 0, 1, 1, 0)
    Tex(fr, "OVERLAY", AF .. "UI-Achievement-WoodBorder-Corner", 64, 64, "BOTTOMRIGHT", -4, 3, 1, 0, 1, 0)
end
Skin(f, W, H)
f:EnableMouse(true)
f:SetMovable(true)
f:SetClampedToScreen(true)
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

-- Помощники: всё создаётся на текущей странице cur
local cur = f

local function Tip(frame, title, text)
    if not title then return end
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 0.82, 0)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Label(text, x, y, font, width)
    local l = cur:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
    l:SetPoint("TOPLEFT", cur, "TOPLEFT", x, y)
    l:SetText(text)
    if width then l:SetWidth(width); l:SetJustifyH("LEFT") end
    return l
end

local function Header(text, x, y, width)
    local l = Label("|cffffd100" .. text .. "|r", x, y, "GameFontNormal", width)
    local line = cur:CreateTexture(nil, "ARTWORK")
    line:SetTexture(1, 0.82, 0, 0.25)
    line:SetHeight(1)
    line:SetWidth(width or COL)
    line:SetPoint("TOPLEFT", cur, "TOPLEFT", x, y - 15)
    return l
end

-- Кнопка: текст, ширина, x, y, действие, подсказка (заголовок, текст), родитель
local function Btn(text, w, x, y, onClick, tipTitle, tipText, parent)
    parent = parent or cur
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(w)
    b:SetHeight(22)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    Tip(b, tipTitle, tipText)
    return b
end

local function Edit(w, x, y, default, tipTitle, tipText)
    local e = CreateFrame("EditBox", nil, cur, "InputBoxTemplate")
    e:SetWidth(w)
    e:SetHeight(20)
    e:SetPoint("TOPLEFT", cur, "TOPLEFT", x + 6, y)
    e:SetAutoFocus(false)
    e:SetText(default or "")
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    Tip(e, tipTitle, tipText)
    return e
end

local function Val(e) return ((e:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- Подпись + поле + «ОК» в одну строку
local function Field(label, x, y, lw, ew, default, onOk, tipTitle, tipText)
    Label(label, x, y - 4)
    local e = Edit(ew, x + lw, y, default, tipTitle, tipText)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus(); onOk(Val(self)) end)
    Btn("ОК", 34, x + lw + ew + 10, y, function() onOk(Val(e)) end, tipTitle, tipText)
    return e
end

-- Кнопка с подтверждением вторым кликом
local function ConfirmBtn(text, w, x, y, action, tipTitle, tipText)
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
        action()
    end, tipTitle, (tipText and (tipText .. "\n") or "") .. "Нужно нажать два раза.")
    return b
end

-- Подтверждение окном игры (StaticPopup)
StaticPopupDialogs["CHRONICLES_EDITOR_CONFIRM"] = {
    text = "%s", button1 = YES or "Да", button2 = NO or "Нет",
    OnAccept = function(self, data) if data then data() end end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}
local function Confirm(text, fn) StaticPopup_Show("CHRONICLES_EDITOR_CONFIRM", text, nil, fn) end

-- Прокручиваемый список: колесо мыши, полоса «n–m из k», выделение строки
local function List(x, y, w, rows, onClick, render)
    local L = { offset = 0, items = {}, rows = {}, sel = nil }
    local box = CreateFrame("Frame", nil, cur)
    box:SetPoint("TOPLEFT", cur, "TOPLEFT", x, y)
    box:SetWidth(w)
    box:SetHeight(rows * 18 + 22)
    box:SetBackdrop(PANEL)
    box:SetBackdropColor(0, 0, 0, 0.5)
    box:EnableMouseWheel(true)
    L.box = box
    for i = 1, rows do
        local b = CreateFrame("Button", nil, box)
        b:SetWidth(w - 10)
        b:SetHeight(18)
        b:SetPoint("TOPLEFT", box, "TOPLEFT", 5, -4 - (i - 1) * 18)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(b)
        bg:SetTexture(1, 0.82, 0, 0.25)
        bg:Hide()
        b.bg = bg
        local ic = b:CreateTexture(nil, "ARTWORK")
        ic:SetWidth(16); ic:SetHeight(16)
        ic:SetPoint("LEFT", b, "LEFT", 2, 0)
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.icon = ic
        local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        t:SetPoint("LEFT", b, "LEFT", 4, 0)
        t:SetWidth(w - 18)
        t:SetJustifyH("LEFT")
        b.text = t
        b:SetScript("OnClick", function(self) if self.item then onClick(self.item, self.idx) end end)
        L.rows[i] = b
    end
    local foot = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    foot:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -8, 5)
    function L:Refresh()
        local n = #self.items
        if self.offset > math.max(0, n - rows) then self.offset = math.max(0, n - rows) end
        for i = 1, rows do
            local b = self.rows[i]
            local idx = self.offset + i
            local it = self.items[idx]
            b.item, b.idx = it, idx
            if it then
                local text, selected, icon = render(it, idx)
                b.text:SetText(text)
                if icon then
                    b.icon:SetTexture("Interface\\Icons\\" .. icon); b.icon:Show()
                    b.text:SetPoint("LEFT", b, "LEFT", 22, 0); b.text:SetWidth(w - 36)
                else
                    b.icon:Hide()
                    b.text:SetPoint("LEFT", b, "LEFT", 4, 0); b.text:SetWidth(w - 18)
                end
                if selected then b.bg:Show() else b.bg:Hide() end
                b:Show()
            else
                b:Hide()
            end
        end
        foot:SetText(n == 0 and "пусто" or (n <= rows and (n .. " шт.") or
            string.format("%d–%d из %d · колесо мыши", self.offset + 1, math.min(n, self.offset + rows), n)))
    end
    function L:Set(items) self.items = items or {}; self:Refresh() end
    function L:Show(idx) -- прокрутить так, чтобы строка idx была видна
        if idx <= self.offset then self.offset = idx - 1 elseif idx > self.offset + rows then self.offset = idx - rows end
        self:Refresh()
    end
    box:SetScript("OnMouseWheel", function(_, delta)
        L.offset = math.max(0, L.offset - delta * 3)
        L:Refresh()
    end)
    return L
end

-- Выпадающий список
local ddN = 0
local function Drop(x, y, w, init)
    ddN = ddN + 1
    local d = CreateFrame("Frame", "ChroniclesEditorDD" .. ddN, cur, "UIDropDownMenuTemplate")
    d:SetPoint("TOPLEFT", cur, "TOPLEFT", x - 16, y + 2)
    UIDropDownMenu_SetWidth(d, w)
    UIDropDownMenu_Initialize(d, init)
    return d
end
local function DropItem(text, checked, fn)
    local info = UIDropDownMenu_CreateInfo()
    info.text, info.checked, info.func = text, checked, fn
    UIDropDownMenu_AddButton(info)
end

-- Ползунок (OptionsSliderTemplate): значение применяется, когда отпускаешь мышь
local slN = 0
local function Slider(x, y, w, min, max, step, label, onSet, tipTitle, tipText)
    slN = slN + 1
    local name = "ChroniclesEditorSlider" .. slN
    local sl = CreateFrame("Slider", name, cur, "OptionsSliderTemplate")
    sl:SetPoint("TOPLEFT", cur, "TOPLEFT", x, y)
    sl:SetWidth(w)
    sl:SetMinMaxValues(min, max)
    sl:SetValueStep(step)
    _G[name .. "Low"]:SetText(min)
    _G[name .. "High"]:SetText(max)
    local function Txt(v) _G[name .. "Text"]:SetText(label .. ": |cffffffff" .. (math.floor(v / step + 0.5) * step) .. "|r") end
    sl:SetScript("OnValueChanged", function(self, v) Txt(v) end)
    sl:SetScript("OnMouseUp", function(self) if onSet then onSet(math.floor(self:GetValue() / step + 0.5) * step) end end)
    function sl:Set(v) self.quiet = true; self:SetValue(tonumber(v) or min); Txt(tonumber(v) or min); self.quiet = nil end
    Tip(sl, tipTitle, tipText)
    sl:Set(min)
    return sl
end


------------------------------------------------------------------------
-- Шапка: что открыто сейчас, масштаб, свернуть, закрыть
------------------------------------------------------------------------
local banner = f:CreateTexture(nil, "OVERLAY")
banner:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
banner:SetWidth(360); banner:SetHeight(64)
banner:SetPoint("TOP", f, "TOP", 0, 12)
local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", f, "TOP", 0, -1)
title:SetText("Мастерская Хроник  |cff999999v" .. VERSION .. "|r")

local ctxText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
ctxText:SetPoint("TOPLEFT", f, "TOPLEFT", CX, -30)
ctxText:SetWidth(CW - 170)
ctxText:SetJustifyH("LEFT")

local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

local function SetScale(s)
    s = math.max(0.6, math.min(1.4, s))
    f:SetScale(s)
    if DB then DB.scale = s end
end
local mini, runText -- свёрнутая панель и строка «что идёт» (ниже)
cur = f
Btn("A−", 30, W - 150, -26, function() SetScale(f:GetScale() - 0.1) end, "Мельче", "Уменьшить окно билдера.")
Btn("A+", 30, W - 118, -26, function() SetScale(f:GetScale() + 0.1) end, "Крупнее", "Увеличить окно билдера.")


local function UpdateContext()
    local parts = {}
    if chap.id then
        local run = (chap.stage and chap.stage ~= "") and ("|cff88ff88этап «" .. chap.stage .. "»|r") or "|cff999999не запущена|r"
        parts[#parts + 1] = "Глава: |cffffffff" .. (chap.title or chap.id) .. "|r, " .. run
    else
        parts[#parts + 1] = "Глава: |cff999999не выбрана|r"
    end
    parts[#parts + 1] = "Сцена: " .. (state.id and ("|cffffffff" .. state.id .. "|r" .. (state.dirty and "|cffff8800*|r" or "")) or "|cff999999не открыта|r")
    ctxText:SetText(table.concat(parts, "    "))
    if runText then
        runText:SetText((chap.stage and chap.stage ~= "") and ("|cff88ff88Идёт:|r " .. (chap.title or chap.id or "") .. ", этап «" .. chap.stage .. "»")
            or "|cff999999Глава не запущена|r")
    end
end

------------------------------------------------------------------------
-- Меню слева и страницы
------------------------------------------------------------------------
local side = CreateFrame("Frame", nil, f)
side:SetPoint("TOPLEFT", f, "TOPLEFT", 25, -23)
side:SetWidth(SIDE_W)
side:SetHeight(H - 110)
local parch = side:CreateTexture(nil, "BACKGROUND")
parch:SetTexture(AF .. "UI-Achievement-Parchment")
parch:SetAllPoints(side)
local wm = side:CreateTexture(nil, "BORDER")
wm:SetTexture(AF .. "UI-Achievement-AchievementWatermark")
wm:SetWidth(SIDE_W); wm:SetHeight(SIDE_W)
wm:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 0, 0)
wm:SetAlpha(0.5)

-- Кнопка меню как категория в окне достижений
local function NavBtn(text, y, onClick, tipTitle, tipText)
    local b = CreateFrame("Button", nil, side)
    b:SetWidth(SIDE_W - 12); b:SetHeight(24)
    b:SetPoint("TOPLEFT", side, "TOPLEFT", 6, y)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(AF .. "UI-Achievement-Category-Background")
    bg:SetTexCoord(0, 0.6640625, 0, 1)
    bg:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0); bg:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0)
    bg:SetHeight(32)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture(AF .. "UI-Achievement-Category-Highlight")
    hl:SetTexCoord(0, 0.6640625, 0, 1)
    hl:SetBlendMode("ADD")
    hl:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0); hl:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, -7)
    b:SetHighlightTexture(hl)
    local fs = b:CreateFontString(nil, "ARTWORK", "GameFontNormalLeftBottom")
    fs:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 16, 4)
    fs:SetText(text)
    b.label = fs
    function b:SetText(t) self.label:SetText(t) end
    b:SetScript("OnClick", onClick)
    Tip(b, tipTitle, tipText)
    return b
end

local pages, navs = {}, {}
local NAV = {
    { key = "route", title = "Путь",     tip = "Все места проекта по порядку сюжета. «Далее» — к следующему месту." },
    { key = "chap",  title = "Глава",    tip = "Выбрать главу, расставить её точки и NPC, запустить с любого этапа." },
    { key = "scene", title = "Сцена",    tip = "Открыть сцену, ставить NPC и объекты, менять выбранного." },
    { key = "tele",  title = "Телепорт", tip = "Точки телепорта сервера, свои точки, мои координаты." },
    { key = "tools", title = "Сервис",   tip = "Сброс прогресса, пролог, проверка сервера." },
}
local function Page()
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", f, "TOPLEFT", CX, -56)
    p:SetWidth(CW)
    p:SetHeight(H - 56 - 90)
    p:Hide()
    return p
end

local OnTab = {} -- что запросить у сервера при открытии раздела
local function ShowTab(name)
    if not pages[name] then name = "route" end
    for k, page in pairs(pages) do
        if k == name then page:Show() else page:Hide() end
        navs[k]:SetText(k == name and ("|cffffffff" .. navs[k].title .. "|r") or navs[k].title)
        if k == name then navs[k]:LockHighlight() else navs[k]:UnlockHighlight() end
    end
    if DB then DB.tab = name end
    if OnTab[name] then OnTab[name]() end
end

for i, n in ipairs(NAV) do
    pages[n.key] = Page()
    local b = NavBtn(n.title, -10 - (i - 1) * 30, function() ShowTab(n.key) end, n.title, n.tip)
    b.title = n.title
    navs[n.key] = b
end
NavBtn("Армори", -10 - #NAV * 30 - 14, function()
    if SlashCmdList["CHRONICLESARMORY"] then SlashCmdList["CHRONICLESARMORY"]("") end
end, "Армори (/arm)", "Справочник предметов, заклинаний, аур, NPC и объектов: примерить, выдать, дать NPC сцены.")
NavBtn("Задания…", -10 - #NAV * 30 - 44, function()
    if ChroniclesQuestWizard_Open then ChroniclesQuestWizard_Open()
    else DEFAULT_CHAT_FRAME:AddMessage("|cff88ff88[Билдер]|r Мастер заданий ещё не установлен: обнови аддон.") end
end, "Задания (/quest)", "Мастер заданий: кто даёт, что сделать, награда.")
NavBtn("Создать NPC…", -10 - #NAV * 30 - 74, function()
    if ChroniclesNpcWizard_Open then ChroniclesNpcWizard_Open()
    else DEFAULT_CHAT_FRAME:AddMessage("|cff88ff88[Билдер]|r Мастер NPC ещё не установлен: обнови аддон.") end
end, "Мастер NPC (/npc)", "Новый NPC по шагам: фракция, раса, пол, внешность, одежда.")

local NO_SERVER = "|cffff6060Сервер не ответил. На сервере: cd ~/wot && git pull, затем reload ale.|r"

------------------------------------------------------------------------
-- Низ окна: запуск главы и ответ сервера
------------------------------------------------------------------------
local bar = CreateFrame("Frame", nil, f)
bar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 25, 23)
bar:SetWidth(W - 50)
bar:SetHeight(58)
bar:SetBackdrop(PANEL)
bar:SetBackdropColor(0, 0, 0, 0.6)

local ChapterDump
local function ChapArg() return chap.id and (" " .. chap.id) or "" end
-- Квадратная кнопка-иконка (как на панели действий)
local function IconBtn(parent, icon, size, x, y, onClick, tipTitle, tipText)
    local b = CreateFrame("Button", nil, parent, "ActionButtonTemplate")
    b:SetWidth(size); b:SetHeight(size)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetAllPoints(b)
    ic:SetTexture("Interface\\Icons\\" .. icon)
    b:SetScript("OnClick", onClick)
    Tip(b, tipTitle, tipText)
    return b
end
local function RunButtons(parent, x, y, size)
    IconBtn(parent, "INV_Misc_Horn_01", size, x, y, function() Chapter("test" .. ChapArg()); Later(4, ChapterDump) end,
        "Запустить главу", "Перенесёт к началу выбранной главы и запустит её (.chapter test). Для боя — .gm off.")
    IconBtn(parent, "Spell_Holy_Resurrection", size, x + size + 6, y, function() Chapter("restart"); Later(2, ChapterDump) end,
        "Заново", "Перезапустить главу, где ты стоишь, с начала: убрать волны, расставить NPC (.chapter restart).")
    IconBtn(parent, "Spell_Nature_TimeStop", size, x + (size + 6) * 2, y, function() Chapter("stop"); Later(0.7, ChapterDump) end,
        "Стоп", "Остановить главу, где ты стоишь (.chapter stop).")
end
RunButtons(bar, 10, -9, 40)
runText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
runText:SetPoint("TOPLEFT", bar, "TOPLEFT", 160, -14)
runText:SetWidth(W - 50 - 160 - 110)
runText:SetJustifyH("LEFT")
local lastMsg = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
lastMsg:SetPoint("TOPLEFT", bar, "TOPLEFT", 160, -32)
lastMsg:SetWidth(W - 50 - 160 - 110)
lastMsg:SetJustifyH("LEFT")
lastMsg:SetText("|cff999999Здесь будет последний ответ сервера.|r")
cur = bar
local ddRunMore = Drop(W - 50 - 104, -14, 30, function()
    DropItem("Статус главы", false, function() Chapter("status"); Later(0.7, ChapterDump) end)
    DropItem("Союзники: кто дерётся", false, function() Chapter("allies") end)
    DropItem("Очистить остатки главы", false, function() Chapter("clear") end)
    DropItem("Проверить главу", false, function() Chapter("check" .. ChapArg()) end)
end)
UIDropDownMenu_SetText(ddRunMore, "…")
Btn("_", 26, W - 50 - 36, -16, function() f:Hide(); mini:Show(); if DB then DB.mini = true end end,
    "Свернуть", "Оставить маленькую панель запуска главы. Развернуть — кнопкой на ней или /sb.")
cur = f

-- Свёрнутая панель
mini = CreateFrame("Frame", "ChroniclesEditorMini", UIParent)
mini:SetWidth(190)
mini:SetHeight(40)
mini:SetPoint("TOP", UIParent, "TOP", 0, -120)
mini:SetFrameStrata("DIALOG")
mini:SetBackdrop(PANEL)
mini:SetBackdropColor(0, 0, 0, 0.8)
mini:EnableMouse(true)
mini:SetMovable(true)
mini:SetClampedToScreen(true)
mini:RegisterForDrag("LeftButton")
mini:SetScript("OnDragStart", function(self) self:StartMoving() end)
mini:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
mini:Hide()
RunButtons(mini, 8, -5, 30)
Btn("Окно", 60, 120, -9, function() mini:Hide(); f:Show(); if DB then DB.mini = false end end,
    "Развернуть", "Открыть билдер целиком.", mini)

------------------------------------------------------------------------
-- Раздел «Путь»: список мест по сюжету | выбранное место
------------------------------------------------------------------------
local RefreshRoute
do
cur = pages.route
local LW = 400
local RX2 = LW + 12
local RW = CW - RX2
local function RouteGo(i)
    if not route.items[i] then return end
    route.sel = i
    Send(".route go " .. i)
    RefreshRoute()
end
local routeList
local function Step(dir)
    local i = (route.cur > 0 and route.cur or route.sel) + dir
    while route.items[i] and not route.items[i].canGo do i = i + dir end
    if route.items[i] then routeList:Show(i); RouteGo(i) end
end
local H2 = math.floor((LW - 4) / 2)
Btn("<< Назад", H2, 0, 0, function() Step(-1) end, "Назад", "К предыдущему поставленному месту сюжета.")
Btn("Далее >>", H2, H2 + 4, 0, function() Step(1) end, "Далее", "К следующему поставленному месту сюжета.")
routeList = List(0, -28, LW, 20, function(it, idx)
    if route.sel == idx then RouteGo(idx) else route.sel = idx; RefreshRoute() end
end, function(it, idx)
    local items = route.items
    local head = (idx == 1 or items[idx - 1].section ~= it.section) and ("|cffffd100" .. it.section .. "|r · ") or "    "
    local icon = (idx == route.cur) and "Ability_Warrior_BattleShout" or (it.ok and "INV_Misc_Map_01" or "INV_Misc_QuestionMark")
    return idx .. ". " .. head .. it.title, idx == route.sel, icon
end)
route.head = Label("", 0, -420, "GameFontDisableSmall", LW)

Header("Место", RX2, 0, RW)
local rTitle = Label("Выбери место в списке.", RX2, -22, "GameFontHighlight", RW)
local rMap = Label("", RX2, -42, nil, RW)
local rNote = Label("", RX2, -60, "GameFontDisableSmall", RW)
rNote:SetHeight(40); rNote:SetJustifyV("TOP")
Btn("Перенестись", RW, RX2, -108, function() if route.sel > 0 then RouteGo(route.sel) end end,
    "Перенестись", "К выбранному месту (.route go N). Второй клик по строке делает то же.")
Btn("Отметить текущим", RW, RX2, -134, function()
    if route.sel > 0 then route.cur = route.sel; if DB then DB.routeCur = route.cur end; RefreshRoute() end
end, "Отметить текущим", "«Далее» и «Назад» поведут отсюда.")
Btn("Обновить список", RW, RX2, -170, function() Send(".route") end, "Обновить", "Заново запросить места (.route).")
local rNow = Label("", RX2, -204, nil, RW)

RefreshRoute = function()
    routeList:Set(route.items)
    local it = route.items[route.sel]
    rTitle:SetText(it and (route.sel .. ". " .. it.section .. " · " .. it.title) or "Выбери место в списке.")
    rMap:SetText(it and (it.map ~= "" and it.map or "") or "")
    rNote:SetText(it and (it.ok and "|cff88ff88поставлено|r" or ("|cffff6060" .. it.note .. "|r")) or "")
    local c = route.items[route.cur]
    rNow:SetText(c and ("|cffffff00Сейчас:|r " .. route.cur .. ". " .. c.title) or "Нажми «Далее», чтобы начать с первого места")
end
OnTab.route = function()
    route.waiting = true
    Send(".route")
    route.head:SetText("")
    Later(3, function() if route.waiting then route.head:SetText(NO_SERVER) end end)
end
end

------------------------------------------------------------------------
local RefreshChap -- раздел «Глава» (ниже)
------------------------------------------------------------------------
-- Раздел «Глава»: главы | этапы и точки | выбранная точка, сцена главы, NPC, тест
------------------------------------------------------------------------
ChapterDump = function()
    chap.waiting = true
    Chapter("dump" .. ChapArg())
    Later(3, function() if chap.waiting and chap.head then chap.head:SetText(NO_SERVER) end end)
end
do
cur = pages.chap
local C1, C2 = 190, 220
local X2 = C1 + 8
local X3 = X2 + C2 + 8
local C3 = CW - X3
local TEAM_TITLE = { alliance = "Альянс", horde = "Орда" }
local npcBtns, scnBtns = {}, {}
local function AfterChange() Later(0.7, ChapterDump) end
local function ChapOfTeam(team)
    local out = {}
    for _, c in ipairs(chap.list) do if c.team == team then out[#out + 1] = c end end
    table.sort(out, function(a, b)
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return a.title < b.title
    end)
    return out
end
local function OpenChapScene()
    if not chap.scene then return end
    if chap.sceneExists then Do("edit " .. chap.scene) else Do("new " .. chap.scene) end
end
local function Load(id)
    chap.id, chap.sel = id, nil
    if DB then DB.chapter = id end
    ChapterDump()
end

-- Колонка 1: фракция и главы
local teamBtns = {}
local T2 = math.floor((C1 - 4) / 2)
for i, team in ipairs({ "horde", "alliance" }) do
    teamBtns[team] = Btn(TEAM_TITLE[team], T2, (i - 1) * (T2 + 4), 0, function()
        chap.team_pick = team
        if DB then DB.chapTeam = team end
        RefreshChap()
    end, TEAM_TITLE[team], "Главы этой фракции.")
end
local chapList = List(0, -28, C1, 16, function(c) Load(c.id) end, function(c)
    local ok = c.total and c.total > 0 and c.set == c.total
    local cnt = c.total and (" |cff" .. (ok and "88ff88" or "ff6060") .. c.set .. "/" .. c.total .. "|r") or ""
    return (c.level and c.level > 0 and ("|cff999999" .. c.level .. "|r  ") or "") .. c.title .. cnt .. (c.done and " |cff88ff88пройдена|r" or ""),
        c.id == chap.id, c.done and "Achievement_Quests_Completed_08" or (ok and "INV_Misc_Book_09" or "INV_Misc_Book_08")
end)
-- прогресс цепочки: на выбранного игрока, иначе на себя
Btn("Засчитать", T2, 0, -364, function()
    if not chap.id then return end
    Confirm("Засчитать главу " .. chap.id .. "?\nОткроется следующая глава цепочки.\n(.chapter complete " .. chap.id .. ")", function()
        Chapter("complete " .. chap.id); AfterChange()
    end)
end, "Засчитать главу", "Задание главы сдаётся, портал А'дала ведёт в следующую главу (.chapter complete). На выбранного игрока или на тебя.")
Btn("Сбросить", T2, T2 + 4, -364, function()
    if not chap.id then return end
    Confirm("Сделать главу " .. chap.id .. " снова не пройденной?\n(.chapter reset " .. chap.id .. ")", function()
        Chapter("reset " .. chap.id); AfterChange()
    end)
end, "Сбросить главу", "Только эта глава снова не пройдена, остальные не трогаются (.chapter reset).")
Btn("К началу главы", C1, 0, -392, function()
    if not chap.id then return end
    Chapter("go " .. chap.id)
    Later(1.5, ChapterDump)
    chap.openScene = true
    Later(3.5, function() if chap.openScene and chap.scene then chap.openScene = false; OpenChapScene() end end)
end, "К началу главы", "Перенесёт к началу главы и откроет её сцену для правки (.chapter go).")

-- Колонка 2: дерево этапов и точек
local chapHead = Label("Глава не выбрана", X2, 0, "GameFontNormal", C2)
chap.head = chapHead
local collapsed = {}
local tree = List(X2, -18, C2, 20, function(it)
    if it.stage then collapsed[it.stage] = not collapsed[it.stage]; RefreshChap() return end
    if chap.sel == it.pt.name and it.pt.set then Chapter("goto " .. it.pt.name); AfterChange() end
    chap.sel = it.pt.name
    RefreshChap()
end, function(it)
    if it.stage then
        local cur_ = chap.stage == it.stage
        return (collapsed[it.stage] and "+ " or "- ") .. "|cff" .. (cur_ and "ffff00" or "ffd100") .. (it.title ~= "" and it.title or it.stage) ..
            "|r |cff999999" .. (it.stage == "_other" and "" or it.stage) .. (cur_ and ", идёт" or "") .. "|r", false, cur_ and "Ability_Warrior_BattleShout" or "INV_Misc_Note_01"
    end
    local pt = it.pt
    return "   " .. pt.name .. (pt.set and ("  |cff999999" .. (pt.dist ~= "" and (pt.dist .. " м") or "") .. "|r") or "  |cffff6060нет|r"),
        pt.name == chap.sel, pt.set and "INV_Misc_Map_01" or "INV_Misc_QuestionMark"
end)

-- Колонка 3: выбранная точка
Header("Точка", X3, 0, C3)
local ptText = Label("Выбери точку в дереве.", X3, -20, nil, C3)
ptText:SetHeight(30); ptText:SetJustifyV("TOP")
local function WithPoint(fn) return function() if chap.sel then fn(chap.sel) end end end
local P2 = math.floor((C3 - 4) / 2)
local slRad
Btn("Туда", P2, X3, -52, WithPoint(function(n) Chapter("goto " .. n); AfterChange() end), "Перенестись", "К выбранной точке (.chapter goto).")
Btn("Поставить здесь", P2, X3 + P2 + 4, -52, WithPoint(function(n)
    Chapter("point " .. n .. " " .. math.floor(slRad:GetValue() + 0.5)); AfterChange()
end), "Поставить точку здесь", "Туда, где ты стоишь, с радиусом ниже (.chapter point имя радиус).")
slRad = Slider(X3 + 8, -92, C3 - 16, 2, 30, 1, "Радиус, м", nil, "Радиус", "Насколько близко подойти, чтобы точка сработала.")
slRad:Set(6)
ConfirmBtn("Удалить точку", C3, X3, -118, WithPoint(function(n) Chapter("delpoint " .. n); AfterChange() end),
    "Удалить точку", "Убрать из файла точек (.chapter delpoint).")

Header("Сцена главы", X3, -148, C3)
local scnText = Label("", X3, -168, nil, C3)
local bOpenScene = Btn("Открыть", P2, X3, -184, function() OpenChapScene(); ShowTab("scene") end,
    "Открыть сцену главы", "Расстановка союзников. Откроется раздел «Сцена».")
Btn("Сохранить", P2, X3 + P2 + 4, -184, function() Do("save"); AfterChange() end, "Сохранить сцену", "(.scene save)")
for i = 1, 2 do
    scnBtns[i] = Btn("", C3, X3, -208 - (i - 1) * 24, function(self)
        if self.value then Do((chap.scenes[self.value] and "edit " or "new ") .. self.value); ShowTab("scene") end
    end, "Доп. сцена главы", "Например, лагерь, который появляется по ходу главы.")
    scnBtns[i]:Hide()
end

Header("Нужные NPC (на моё место)", X3, -262, C3)
for i = 1, 4 do
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    npcBtns[i] = Btn("", P2, X3 + col * (P2 + 4), -282 - row * 24, function(self)
        if self.value then Do("npc " .. self.value.entry .. " " .. self.value.tag) end
    end, "NPC главы", "Поставить NPC с нужной меткой туда, где ты стоишь. Сначала открой сцену главы.")
    npcBtns[i]:Hide()
end

Header("Тест", X3, -336, C3)
local ddStage
ddStage = Drop(X3, -356, C3 - 90, function()
    for _, st in ipairs(chap.stages) do
        DropItem(st, chap.stagePick == st, function() chap.stagePick = st; UIDropDownMenu_SetText(ddStage, st) end)
    end
end)
Btn("Тест", 50, X3 + C3 - 50, -356, function()
    if chap.stagePick then Chapter("test" .. ChapArg() .. " " .. chap.stagePick); Later(4, ChapterDump) end
end, "Тест с этапа", "Перенесёт к месту этапа и запустит главу с него (.chapter test глава этап).")
Label("|cff999999Для боя выключи режим GM: .gm off|r", X3, -386, nil, C3)

local function Fill(pool, items, text)
    for i, b in ipairs(pool) do
        local v = items[i]
        b.value = v
        if v then b:SetText(text(v)); b:Show() else b:Hide() end
    end
end

RefreshChap = function()
    if not chap.team_pick then
        for _, c in ipairs(chap.list) do if c.id == chap.id then chap.team_pick = c.team end end
        chap.team_pick = chap.team_pick or (DB and DB.chapTeam) or "horde"
    end
    for team, b in pairs(teamBtns) do
        b:SetText(team == chap.team_pick and ("|cffffffff" .. TEAM_TITLE[team] .. "|r") or TEAM_TITLE[team])
        if team == chap.team_pick then b:LockHighlight() else b:UnlockHighlight() end
    end
    chapList:Set(ChapOfTeam(chap.team_pick))
    -- дерево: этап → его точки; точки без этапа — в конце
    local byName, items, used = {}, {}, {}
    for _, pt in ipairs(chap.pts) do byName[pt.name] = pt end
    for _, st in ipairs(chap.stageInfo or {}) do
        items[#items + 1] = { stage = st.id, title = st.title }
        for _, n in ipairs(st.pts) do
            if byName[n] then
                used[n] = true
                if not collapsed[st.id] then items[#items + 1] = { pt = byName[n] } end
            end
        end
    end
    local rest = {}
    for _, pt in ipairs(chap.pts) do if not used[pt.name] then rest[#rest + 1] = pt end end
    if #rest > 0 then
        items[#items + 1] = { stage = "_other", title = "Другие точки" }
        if not collapsed._other then for _, pt in ipairs(rest) do items[#items + 1] = { pt = pt } end end
    end
    tree:Set(items)
    if not chap.id then
        chapHead:SetText("Выбери главу слева")
    else
        local set = 0
        for _, pt in ipairs(chap.pts) do if pt.set then set = set + 1 end end
        chapHead:SetText((chap.title or chap.id) .. "  |cff999999точек " .. set .. "/" .. #chap.pts .. "|r")
    end
    local selPt = chap.sel and byName[chap.sel]
    ptText:SetText(selPt and ("|cffffffff" .. selPt.name .. "|r — " .. selPt.desc .. (selPt.set and "" or "  |cffff6060не поставлена|r"))
        or "Выбери точку в дереве. Второй клик — перенестись.")
    if selPt and selPt.r ~= "" then slRad:Set(selPt.r) end
    scnText:SetText(chap.scene and (chap.scene .. (chap.sceneExists and "  |cff88ff88есть|r" or "  |cffff6060ещё нет|r")) or "—")
    bOpenScene:SetText(chap.sceneExists and "Открыть" or "Создать")
    Fill(npcBtns, chap.npcs, function(v) return v.desc end)
    local extra = {}
    for id in pairs(chap.scenes) do extra[#extra + 1] = id end
    table.sort(extra)
    Fill(scnBtns, extra, function(id) return (chap.scenes[id] and "Доп. сцена: " or "Создать: ") .. id end)
    local hasStage = false
    for _, st in ipairs(chap.stages) do if st == chap.stagePick then hasStage = true end end
    if not hasStage then chap.stagePick = chap.stages[1] end
    UIDropDownMenu_SetText(ddStage, chap.stagePick or "—")
    UpdateContext()
end
OnTab.chap = ChapterDump
end

------------------------------------------------------------------------
local Refresh, RefreshFiles, ShowSub, eScene -- раздел «Сцена» (ниже)
------------------------------------------------------------------------
-- Раздел «Сцена»: список NPC | 3D-модель | свойства выбранного (как журнал маунтов)
------------------------------------------------------------------------
do
cur = pages.scene
local LC = 210
local MX, MW = LC + 8, 170
local IX = MX + MW + 8
local IC = CW - IX
local FL = 62 -- ширина подписей

local EMOTES = { { 0, "Нет" }, { 468, "Руки вверх (поток силы)" }, { 26, "Стоит" }, { 333, "Боевая стойка" }, { 375, "Стойка, двуручное" },
    { 13, "Сидит" }, { 68, "На коленях" }, { 12, "Спит" }, { 65, "Мёртв" }, { 64, "Оглушён" }, { 10, "Танцует" },
    { 378, "Говорит" }, { 392, "Смеётся" }, { 391, "Рычит" }, { 29, "Указывает" }, { 173, "Работает" }, { 233, "Копает руду" },
    { 234, "Рубит дерево" }, { 69, "Что-то делает руками" }, { 418, "Ест" }, { 379, "Рыбачит" }, { 431, "Съёжился" },
    { 193, "Готовит заклинание" }, { 313, "Вольно" } }
local function EmoteName(v)
    for _, e in ipairs(EMOTES) do if tostring(e[1]) == tostring(v) then return e[2] end end
    return "анимация " .. tostring(v)
end

-- Армори в режиме выбора (если есть), иначе поле для номера
local pickPop
local function Pick(kind, fn)
    if type(ChroniclesArmory_Pick) == "function" then ChroniclesArmory_Pick(kind, fn) return end
    pickPop.kind, pickPop.fn = kind, fn
    pickPop.title:SetText(kind == "object" and "Номер объекта" or kind == "spell" and "Номер заклинания" or "Номер NPC (entry)")
    pickPop:Show()
end

------------------------------------------------------------------------
-- Колонка 1: какая сцена, список, добавить
------------------------------------------------------------------------
eScene = Edit(LC - 64, 0, 0, "prologue_horde", "Имя сцены", "Латиницей, без пробелов. Стрелка — сохранённые сцены.")
local ddFiles = Drop(LC - 40, 0, 20, function()
    for _, r in ipairs(files) do
        DropItem(string.format("%s  |cff999999(NPC %s, карта %s)|r", r.id, r.npcs, r.map), r.id == fileSel, function()
            fileSel = r.id
            eScene:SetText(r.id)
            Do("edit " .. r.id)
        end)
    end
end)
local function SceneName() return Val(eScene) end
local B3 = math.floor((LC - 6) / 3)
Btn("Открыть", B3, 0, -24, function() Do("edit " .. SceneName()) end, "Открыть сцену", "Поставить NPC сцены в мир для правки (.scene edit).")
Btn("Новая", B3, B3 + 3, -24, function() Do("new " .. SceneName()) end, "Новая сцена", "Создать сцену с этим именем. Точка души сцены = где ты стоишь (.scene new).")
local sceneMore = {
    { "Закрыть (убрать из мира)", function() Do("stop") end },
    { "Телепорт к сцене", function(id) Scene("goto " .. id) end },
    { "Показать на 60 с", function(id) Scene("play " .. id) end },
    { "Перенести вокруг меня", function(id) Do("moveto " .. id) end },
    { "Душа сцены стоит здесь", function() Do("anchor") end },
    { "Всем «руки вверх»", function() Do("emoteall 468") end },
    { "Очистить вокруг (временные NPC)", function() Do("clear") end },
    { "Пролог за Орду", function() Send(".prologue horde") end },
    { "Пролог за Альянс", function() Send(".prologue alliance") end },
}
local ddMore = Drop((B3 + 3) * 2, -24, B3 - 34, function()
    for _, m in ipairs(sceneMore) do DropItem(m[1], false, function() m[2](SceneName()) end) end
end)

local summary = Label("Сцена не открыта", 0, -52, "GameFontNormal", LC)
local eFilter = Edit(LC - 14, 0, -68, "", "Поиск", "Фильтр списка по имени, метке или номеру.")
local function Describe(r, long)
    if r.kind == "npc" then
        local s = (r.name ~= "" and r.name or ("NPC " .. r.entry))
        if r.tag ~= "" then
            local col = (r.faction == "14" and "ff6060") or (r.faction == "35" and "88ff88") or "ffd100"
            s = s .. " |cff" .. col .. r.tag .. "|r"
        end
        if long then
            s = s .. "  |cff999999entry " .. r.entry .. (r.act ~= "stand" and (", " .. r.act) or "") .. "|r"
        end
        return s .. "  |cff999999" .. r.dist .. " м|r"
    end
    return string.format("Объект %s  |cff999999%s м|r", r.entry, r.dist)
end
local ACT_ICON = { stand = "Ability_Warrior_DefensiveStance", wander = "Ability_Tracking", patrol = "Ability_Rogue_Sprint",
    walk = "Spell_Nature_Swiftness", follow = "Ability_Hunter_BeastCall", attack = "Ability_Warrior_Charge" }
local elemList = List(0, -92, LC, 14, function(r) Do("pick " .. r.kind .. " " .. r.i) end, function(r)
    local icon = r.kind == "obj" and "INV_Misc_Bag_10" or ACT_ICON[r.act or "stand"] or ACT_ICON.stand
    return Describe(r), r.kind == state.selKind and r.i == state.selI, icon
end)
local function Filtered()
    local q = Val(eFilter):lower()
    if q == "" then return state.rows end
    local out = {}
    for _, r in ipairs(state.rows) do
        local hay = ((r.name or "") .. " " .. (r.tag or "") .. " " .. r.entry):lower()
        if hay:find(q, 1, true) then out[#out + 1] = r end
    end
    return out
end
eFilter:SetScript("OnTextChanged", function() elemList:Set(Filtered()) end)

local ringPop
Btn("+ NPC", B3, 0, -372, function() Pick("npc", function(id) Do("npc " .. id) end) end,
    "Добавить NPC", "Выбрать в «Армори» и поставить на твоё место (.scene npc entry). Метку — во вкладке «Вид».")
Btn("+ Объ.", B3, B3 + 3, -372, function() Pick("object", function(id) Do("obj " .. id) end) end,
    "Добавить объект", "Выбрать в «Армори» и поставить на твоё место (.scene obj entry).")
Btn("Круг…", B3, (B3 + 3) * 2, -372, function() ringPop:Show() end, "Круг из NPC", "Несколько одинаковых NPC кругом вокруг тебя.")
Btn("Создать NPC…", LC, 0, -398, function()
    if ChroniclesNpcWizard_Open then ChroniclesNpcWizard_Open()
    else DEFAULT_CHAT_FRAME:AddMessage("|cff88ff88[Билдер]|r Мастер NPC ещё не установлен: обнови аддон.") end
end, "Мастер NPC", "Новый NPC по шагам: фракция, раса, пол, внешность, одежда.")

------------------------------------------------------------------------
-- Колонка 2: 3D-модель
------------------------------------------------------------------------
local mbox = CreateFrame("Frame", nil, pages.scene)
mbox:SetPoint("TOPLEFT", pages.scene, "TOPLEFT", MX, 0)
mbox:SetWidth(MW); mbox:SetHeight(300)
mbox:SetBackdrop(PANEL)
mbox:SetBackdropColor(0, 0, 0, 0.7)
local model = CreateFrame("PlayerModel", "ChroniclesEditorModel", mbox)
model:SetPoint("TOPLEFT", mbox, "TOPLEFT", 4, -4)
model:SetPoint("BOTTOMRIGHT", mbox, "BOTTOMRIGHT", -4, 4)
model.facing = 0.6
model:EnableMouse(true)
model:SetScript("OnMouseDown", function(self) self.dragX = GetCursorPosition() end)
model:SetScript("OnMouseUp", function(self) self.dragX = nil end)
model:SetScript("OnUpdate", function(self)
    if not self.dragX then return end
    local x = GetCursorPosition()
    self.facing = self.facing + (x - self.dragX) * 0.02
    self.dragX = x
    self:SetFacing(self.facing)
end)
Tip(model, "Модель", "Тяни мышью, чтобы повернуть. Это окно, NPC в мире не поворачивается.")
local function Turn(d) return function() model.facing = model.facing + d; model:SetFacing(model.facing) end end
Btn("<", 24, MW - 54, -6, Turn(0.4), "Повернуть модель", "", mbox)
Btn(">", 24, MW - 28, -6, Turn(-0.4), "Повернуть модель", "", mbox)
local modelName = Label("", MX, -306, "GameFontNormalLarge", MW)
modelName:SetJustifyH("CENTER")
local modelNote = Label("", MX, -326, "GameFontDisableSmall", MW)
modelNote:SetJustifyH("CENTER")
local M2 = math.floor((MW - 4) / 2)
Btn("Ко мне", M2, MX, -344, function() Do("face") end, "Лицом ко мне", "Повернуть выбранного к тебе (.scene face).")
Btn("Сюда", M2, MX + M2 + 4, -344, function() Do("move") end, "Перенести сюда", "Переставить выбранного на твоё место (.scene move).")
Btn("Ближайший", M2, MX, -368, function() Do("sel") end, "Выбрать ближайшего", "Или просто возьми NPC сцены в цель (.scene sel).")
ConfirmBtn("Удалить", M2, MX + M2 + 4, -368, function() Do("del") end, "Удалить", "Убрать выбранного из сцены (.scene del).")
local modelKey
local function TargetLow()
    local g = UnitGUID("target")
    return g and tonumber(g:sub(-6), 16)
end
local function ShowModel(r)
    if not r or r.kind ~= "npc" then
        model:ClearModel(); modelKey = nil
        modelName:SetText(r and ("Объект " .. r.entry) or "")
        modelNote:SetText(r and "объект в окне не показывается" or "выбери NPC в списке или возьми в цель")
        return
    end
    local fa = ({ ["29"] = "Орда", ["11"] = "Альянс", ["14"] = "враг", ["35"] = "мирный" })[r.faction] or ("сторона " .. r.faction)
    modelName:SetText(r.name ~= "" and r.name or ("NPC " .. r.entry))
    modelNote:SetText("entry " .. r.entry .. " · " .. fa)
    local useUnit = r.low and TargetLow() == r.low -- в цели — показываем настоящий вид (модель, размер, оружие)
    local key = (useUnit and "u" or "c") .. r.entry .. ":" .. (r.display or "") .. ":" .. (r.scale or "")
    if modelKey ~= key then
        modelKey = key
        model:ClearModel()
        if useUnit then model:SetUnit("target")
        elseif not pcall(model.SetCreature, model, tonumber(r.entry)) then
            modelNote:SetText("клиент ещё не видел этого NPC: подойди к нему")
        end
        if not useUnit and r.display ~= "" then modelNote:SetText(modelNote:GetText() .. "|nсвоя модель видна, если взять NPC в цель") end
        model:SetFacing(model.facing)
    end
end

------------------------------------------------------------------------
-- Колонка 3: свойства — вкладки Вид / Поведение / Сдвиг, внизу Отменить / Сохранить
------------------------------------------------------------------------
local subs, subBtns = {}, {}
local function Sub(key)
    local fr = CreateFrame("Frame", nil, pages.scene)
    fr:SetPoint("TOPLEFT", pages.scene, "TOPLEFT", 0, 0)
    fr:SetWidth(CW); fr:SetHeight(1)
    fr:Hide()
    subs[key] = fr
    return fr
end
ShowSub = function(key)
    if not subs[key] then key = "look" end
    for k, fr in pairs(subs) do
        if k == key then fr:Show() else fr:Hide() end
        subBtns[k]:SetText(k == key and ("|cffffffff" .. subBtns[k].title .. "|r") or subBtns[k].title)
        if k == key then subBtns[k]:LockHighlight() else subBtns[k]:UnlockHighlight() end
    end
    if DB then DB.sub = key end
end
local SUBS = { { "look", "Вид", "Имя, метка, модель, размер, анимация, каст." },
    { "act", "Поведение", "Стоит, бродит, патруль, идёт за тобой, нападает. Сторона и реакция." },
    { "move", "Сдвиг", "Подвинуть и повернуть выбранного." } }
for i, sb in ipairs(SUBS) do
    local w = math.floor((IC - 8) / 3)
    subBtns[sb[1]] = Btn(sb[2], w, IX + (i - 1) * (w + 4), 0, function() ShowSub(sb[1]) end, sb[2], sb[3])
    subBtns[sb[1]].title = sb[2]
end
local selText = Label("ничего не выбрано", IX, -28, "GameFontHighlightSmall", IC)

local I2 = math.floor((IC - 4) / 2)
Btn("Отменить", I2, IX, -392, function() if state.id then Do("edit " .. state.id) end end,
    "Отменить изменения", "Перечитать сцену из файла: всё, что не сохранено, пропадёт (.scene edit).")
Btn("Сохранить сцену", I2, IX + I2 + 4, -392, function() Do("save") end, "Сохранить сцену", "Записать в файл (.scene save).")

-- Вид
cur = Sub("look")
local eName, eSub
local function SetName()
    local name, sub = Val(eName), Val(eSub)
    if name ~= "" then Do("name " .. name .. (sub ~= "" and (" ; " .. sub) or "")) end
end
eName = Field("Имя", IX, -48, FL, IC - FL - 50, "", SetName, "Имя", "Имя над головой (.scene name Имя ; Подпись).")
eSub = Field("Подпись", IX, -72, FL, IC - FL - 50, "", SetName, "Подпись", "Строка под именем, например <Сотник>.")
local eSelTag = Field("Метка", IX, -96, FL, 80, "", function(v) Do("tag " .. v) end, "Метка", "По метке глава и другие NPC находят этого NPC (.scene tag).")
local eModel = Field("Модель", IX, -120, FL, 80, "", function(v) Do("model " .. v) end, "Модель (display id)", "Номер внешности. 0 или пусто — как у шаблона (.scene model).")
local slScale = Slider(IX + 8, -160, IC - 16, 0.3, 3, 0.1, "Размер", function(v) Do("scale " .. v) end, "Размер", "1 — обычный (.scene scale).")
Label("Анимация", IX, -196)
local selEmote = "0"
local ddEmote = Drop(IX + FL, -192, IC - FL - 40, function()
    for _, e in ipairs(EMOTES) do
        DropItem(e[2] .. " |cff999999" .. e[1] .. "|r", tostring(e[1]) == selEmote, function() Do("emote " .. e[1]) end)
    end
end)
local castTarget = "soul"
Label("Каст", IX, -228)
local eCast = Edit(48, IX + FL, -224, "", "Заклинание", "Номер заклинания.")
Btn("…", 22, IX + FL + 58, -224, function() Pick("spell", function(id) eCast:SetText(id) end) end, "Выбрать в «Армори»", "")
local bTarget
bTarget = Btn("на душу", 62, IX + FL + 82, -224, function()
    castTarget = (castTarget == "soul") and "self" or "soul"
    bTarget:SetText(castTarget == "soul" and "на душу" or "на себя")
end, "Цель каста", "На душу сцены (игрока) или на себя.")
local eEvery = Edit(22, IX + IC - 30, -224, "0", "Повтор, с", "0 — один раз при показе сцены.")
Btn("Кастовать", I2, IX, -250, function()
    if Val(eCast) ~= "" then Do("cast " .. Val(eCast) .. " " .. castTarget .. " " .. Val(eEvery)) end
end, "Каст", "(.scene cast заклинание цель секунды)")
Btn("Убрать каст", I2, IX + I2 + 4, -250, function() Do("cast 0") end, "Убрать каст", "(.scene cast 0)")
Label("|cff999999Оружие и ауры — в «Армори».|r", IX, -282, nil, IC)

-- Поведение
cur = Sub("act")
local ACTS = { { "stand", "Стоит" }, { "wander", "Бродит" }, { "patrol", "Патруль" },
    { "walk", "Один раз" }, { "follow", "За мной" }, { "attack", "Атакует" } }
local ACT_TITLE = {}
for _, a in ipairs(ACTS) do ACT_TITLE[a[1]] = a[2] end
local actSel = { act = "stand" }
local actBtns, modeFrames = {}, {}
Label("Что делает", IX, -48, "GameFontNormal")
local function PickAct(a)
    if a == "attack" then
        if actSel.target and actSel.target ~= "" then Do("act attack " .. actSel.target)
        else actSel.act = "attack"; Refresh() end -- сначала выбрать цель в списке ниже
    elseif a == "wander" then Do("act wander " .. (actSel.radius or 8))
    else Do("act " .. a) end
end
local AW = math.floor(IC / 6)
for i, a in ipairs(ACTS) do
    local b = CreateFrame("CheckButton", nil, cur, "ActionButtonTemplate")
    b:SetWidth(32); b:SetHeight(32)
    b:SetPoint("TOPLEFT", cur, "TOPLEFT", IX + (i - 1) * AW + math.floor((AW - 32) / 2), -64)
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetAllPoints(b)
    ic:SetTexture("Interface\\Icons\\" .. ACT_ICON[a[1]])
    b:SetScript("OnClick", function(self) self:SetChecked(actSel.act == a[1]); PickAct(a[1]) end)
    Tip(b, a[2], ({ stand = "Стоит на месте.", wander = "Бродит рядом, радиус — ползунком ниже.",
        patrol = "Ходит по точкам пути по кругу.", walk = "Идёт по точкам один раз и встаёт.",
        follow = "Идёт за тобой (игроком сцены).", attack = "Нападает на другого NPC сцены — выбери его ниже." })[a[1]])
    local l = cur:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    l:SetPoint("TOP", b, "BOTTOM", 0, -2)
    l:SetText(a[2])
    b.act, b.label = a[1], l
    actBtns[#actBtns + 1] = b
end
local parentAct = cur
local function Mode(key)
    local fr = CreateFrame("Frame", nil, parentAct)
    fr:SetPoint("TOPLEFT", parentAct, "TOPLEFT", 0, 0)
    fr:SetWidth(CW); fr:SetHeight(1)
    modeFrames[key] = fr
    return fr
end
-- бродит: радиус
cur = Mode("wander")
local slWander = Slider(IX + 8, -132, IC - 16, 2, 30, 1, "Радиус, м", function(v) actSel.radius = v; Do("act wander " .. v) end,
    "Радиус блуждания", "(.scene act wander радиус)")
-- патруль / один раз: путь
cur = Mode("path")
local pathText = Label("Путь: точек нет", IX, -118, "GameFontNormal", IC)
Btn("+ Точка, где я стою", IC, IX, -136, function() Do("wp add") end, "Точка пути",
    "Встань, куда NPC должен прийти, и нажми. Повтори для каждой точки (.scene wp add).")
local P3 = math.floor((IC - 6) / 3)
Btn("− Последняя", P3, IX, -160, function() Do("wp undo") end, "Убрать последнюю точку", "(.scene wp undo)")
ConfirmBtn("Очистить", P3, IX + P3 + 3, -160, function() Do("wp clear") end, "Очистить путь", "(.scene wp clear)")
Btn("В чат", P3, IX + (P3 + 3) * 2, -160, function() Scene("wp list") end, "Точки в чат", "Координаты и расстояние (.scene wp list).")
-- атакует: цель
cur = Mode("attack")
Label("Цель", IX, -126)
local ddTarget = Drop(IX + FL, -122, IC - FL - 40, function()
    local seen = {}
    for _, r in ipairs(state.rows) do
        if r.kind == "npc" and r.tag ~= "" and not seen[r.tag] and not (state.selKind == "npc" and state.selI == r.i) then
            seen[r.tag] = true
            DropItem(r.tag .. " |cff999999" .. (r.name ~= "" and r.name or r.entry) .. "|r", actSel.target == r.tag, function()
                actSel.target = r.tag
                Do("act attack " .. r.tag)
            end)
        end
    end
end)
Label("|cff999999В списке — NPC сцены с меткой. Нет нужного — дай ему метку во вкладке «Вид».|r", IX, -150, nil, IC)
-- общее: бегом, отношение
cur = parentAct
local cbRun = CreateFrame("CheckButton", "ChroniclesEditorRun", cur, "UICheckButtonTemplate")
cbRun:SetPoint("TOPLEFT", cur, "TOPLEFT", IX - 4, -186)
_G["ChroniclesEditorRunText"]:SetText("Бегом")
cbRun:SetScript("OnClick", function(self) Do("run " .. (self:GetChecked() and "on" or "off")) end)
Tip(cbRun, "Бегом", "Как NPC двигается: бегом или шагом (.scene run on|off).")
Header("Отношение", IX, -220, IC)
local FACTIONS = { { 35, "Мирный (35)" }, { 29, "Орда (29)" }, { 11, "Альянс (11)" }, { 14, "Враг всем (14)" } }
local REACTS = { { "passive", "Не отвечает" }, { "defensive", "Отвечает на удар" }, { "aggressive", "Нападает сам" } }
Label("Сторона", IX, -244)
local ddFaction = Drop(IX + FL, -240, IC - FL - 40, function()
    for _, fa in ipairs(FACTIONS) do
        DropItem(fa[2], tostring(fa[1]) == tostring(actSel.faction), function() Do("faction " .. fa[1]) end)
    end
    DropItem("|cffff6060Враг игроков|r (14, нападает сам)", false, function() Do("hostile") end)
end)
Label("Реакция", IX, -272)
local ddReact = Drop(IX + FL, -268, IC - FL - 40, function()
    for _, r in ipairs(REACTS) do DropItem(r[2], actSel.react == r[1], function() Do("react " .. r[1]) end) end
end)
Label("|cff999999Чтобы NPC подрались: одному «Орда», другому «Альянс» и «Атакует» с меткой первого. Бой с игроком проверяй с .gm off.|r", IX, -300, nil, IC)

-- Сдвиг
cur = Sub("move")
local eStepVal = 0.5
local slStep = Slider(IX + 8, -60, IC - 16, 0.1, 5, 0.1, "Шаг, м", function(v) eStepVal = v end, "Шаг", "На сколько метров за нажатие.")
local function Nudge(axis) return function() Do("nudge " .. axis .. " " .. eStepVal) end end
local PX, PY, PS = IX + 20, -100, 40
Btn("Пов", PS, PX, PY, function() Do("nudge rot 15") end, "Повернуть влево", "+15° (.scene nudge rot 15)")
Btn("^", PS, PX + PS + 2, PY, Nudge("f"), "Вперёд", "От твоего взгляда (.scene nudge f шаг)")
Btn("Пов", PS, PX + (PS + 2) * 2, PY, function() Do("nudge rot -15") end, "Повернуть вправо", "−15° (.scene nudge rot -15)")
Btn("<", PS, PX, PY - 24, Nudge("l"), "Влево", "(.scene nudge l шаг)")
Btn("o", PS, PX + PS + 2, PY - 24, function() Do("face") end, "Лицом ко мне", "(.scene face)")
Btn(">", PS, PX + (PS + 2) * 2, PY - 24, Nudge("r"), "Вправо", "(.scene nudge r шаг)")
Btn("v", PS, PX + PS + 2, PY - 48, Nudge("b"), "Назад", "(.scene nudge b шаг)")
Btn("Выше", 56, PX + (PS + 2) * 3 + 8, PY, Nudge("u"), "Выше", "(.scene nudge u шаг)")
Btn("Ниже", 56, PX + (PS + 2) * 3 + 8, PY - 24, Nudge("d"), "Ниже", "(.scene nudge d шаг)")
Label("|cff999999Направления — относительно того, куда смотришь ты.|r", IX, -180, nil, IC)

------------------------------------------------------------------------
-- Всплывающие окна: номер вручную, круг
------------------------------------------------------------------------
local function Popup(w, h, titleText)
    local p = CreateFrame("Frame", nil, pages.scene)
    p:SetWidth(w); p:SetHeight(h)
    p:SetPoint("CENTER", pages.scene, "CENTER", 0, 20)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:SetBackdrop(BACKDROP)
    p:EnableMouse(true)
    p:Hide()
    local t = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOP", p, "TOP", 0, -16)
    t:SetText(titleText)
    p.title = t
    return p
end
pickPop = Popup(240, 110, "Номер")
cur = pickPop
local ePick = Edit(120, 20, -40, "", "Номер", "")
Btn("ОК", 70, 150, -40, function()
    local v = Val(ePick)
    if v ~= "" and pickPop.fn then pickPop.fn(v) end
    pickPop:Hide()
end)
Btn("Отмена", 100, 70, -70, function() pickPop:Hide() end)

ringPop = Popup(280, 230, "Круг из NPC вокруг тебя")
cur = ringPop
local ring = { entry = "3030", emote = 468 }
local ringNpc = Label("NPC: 3030", 20, -42, "GameFontHighlight", 160)
Btn("Выбрать…", 80, 180, -38, function() Pick("npc", function(id) ring.entry = id; ringNpc:SetText("NPC: " .. id) end) end, "Выбрать NPC", "")
local slCount = Slider(24, -80, 232, 1, 20, 1, "Сколько", nil)
local slRadius = Slider(24, -120, 232, 2, 30, 1, "Радиус, м", nil)
slCount:Set(8); slRadius:Set(10)
Label("Анимация", 20, -160)
local ddRingEmote
ddRingEmote = Drop(90, -156, 130, function()
    for _, e in ipairs(EMOTES) do
        DropItem(e[2], ring.emote == e[1], function() ring.emote = e[1]; UIDropDownMenu_SetText(ddRingEmote, e[2]) end)
    end
end)
Btn("Поставить", 110, 24, -192, function()
    Do("ring " .. ring.entry .. " " .. math.floor(slCount:GetValue() + 0.5) .. " " .. math.floor(slRadius:GetValue() + 0.5) .. " " .. ring.emote)
    ringPop:Hide()
end, "Поставить круг", "(.scene ring entry шт радиус анимация)")
Btn("Отмена", 110, 146, -192, function() ringPop:Hide() end)
UIDropDownMenu_SetText(ddRingEmote, EmoteName(468))

------------------------------------------------------------------------
Refresh = function()
    if not state.id then
        summary:SetText("Сцена не открыта")
    else
        summary:SetText(string.format("NPC и объекты (%d)%s", state.npcs + state.objs, state.dirty and "  |cffff8800* не сохранено|r" or ""))
        eScene:SetText(state.id)
    end
    elemList:Set(Filtered())
    local selected
    for idx, r in ipairs(elemList.items) do
        if r.kind == state.selKind and r.i == state.selI then selected = r; elemList:Show(idx) end
    end
    ShowModel(selected)
    if selected then
        selText:SetText(Describe(selected, true))
        if selected.kind == "npc" then
            eModel:SetText(selected.display)
            slScale:Set(selected.scale)
            selEmote = selected.emote
            UIDropDownMenu_SetText(ddEmote, EmoteName(selected.emote))
            eName:SetText(selected.name)
            eSelTag:SetText(selected.tag)
            if selected.cast ~= "0" then
                eCast:SetText(selected.cast)
                eEvery:SetText(selected.castEvery)
                castTarget = selected.castTarget
                bTarget:SetText(castTarget == "soul" and "на душу" or "на себя")
            end
            if actSel.i ~= selected.i or actSel.act ~= "attack" or selected.act == "attack" then
                actSel.act = selected.act
            end
            actSel.i, actSel.run, actSel.react, actSel.faction = selected.i, selected.run, selected.react, selected.faction
            actSel.target = selected.target ~= "" and selected.target or nil
            actSel.radius = tonumber(selected.radius) or 8
        end
    else
        selText:SetText("ничего не выбрано: клик по строке или возьми NPC в цель")
    end
    -- поведение: подсветка кнопки и только нужные настройки
    for _, b in ipairs(actBtns) do b:SetChecked(b.act == actSel.act) end
    modeFrames.wander:Hide(); modeFrames.path:Hide(); modeFrames.attack:Hide()
    if actSel.act == "wander" then modeFrames.wander:Show(); slWander:Set(actSel.radius or 8)
    elseif actSel.act == "patrol" or actSel.act == "walk" then
        modeFrames.path:Show()
        local n = selected and selected.path or 0
        pathText:SetText(n > 0 and ("Путь: " .. n .. " " .. (n == 1 and "точка" or n < 5 and "точки" or "точек")) or "Путь: точек нет — встань и нажми «+ Точка»")
    elseif actSel.act == "attack" then
        modeFrames.attack:Show()
        UIDropDownMenu_SetText(ddTarget, actSel.target or "выбери цель")
    end
    cbRun:SetChecked(actSel.run and true or false)
    local ft = "сторона " .. tostring(actSel.faction)
    for _, fa in ipairs(FACTIONS) do if tostring(fa[1]) == tostring(actSel.faction) then ft = fa[2] end end
    UIDropDownMenu_SetText(ddFaction, ft)
    for _, r in ipairs(REACTS) do if r[1] == actSel.react then UIDropDownMenu_SetText(ddReact, r[2]) end end
    UpdateContext()
end
RefreshFiles = function()
    UIDropDownMenu_SetText(ddFiles, "")
    UIDropDownMenu_SetText(ddMore, "…")
end
OnTab.scene = function() Scene("ls"); Scene("dump") end

end

------------------------------------------------------------------------
-- Раздел «Телепорт»: поиск и список | быстрые места, мои координаты, свои точки
------------------------------------------------------------------------
local RefreshTele, ShowPos, lastPos
do
cur = pages.tele
local LW = 330
local RX2 = LW + 12
local RW = CW - RX2
local eFind = Edit(LW - 120, 0, 0, "", "Поиск", "Часть имени точки телепорта, латиницей. Enter — искать.")
local function Find() Scene("telelist " .. Val(eFind)) end
eFind:SetScript("OnEnterPressed", function(self) self:ClearFocus(); Find() end)
Btn("Найти", 56, LW - 106, 0, Find, "Найти", "(.scene telelist текст)")
Btn("Все", 46, LW - 46, 0, function() eFind:SetText(""); Find() end, "Все точки", "")
local teleSummary = Label("", 0, -26, "GameFontDisableSmall", LW)
local teleList = List(0, -40, LW, 20, function(r) Send(".tele " .. r.name) end, function(r)
    return r.name .. "   |cff999999" .. r.mapName .. "|r", false, "Spell_Arcane_TeleportShattrath"
end)

-- быстрые места
local function Go(name) return function() Send(".tele " .. name) end end
local Q3 = math.floor((RW - 8) / 3)
Btn("Шаттрат", Q3, RX2, 0, Go("Shattrath"), "Шаттрат", "(.tele Shattrath)")
Btn("Чёрные топи", Q3, RX2 + Q3 + 4, 0, Go("TheBlackMorass"), "Чёрные топи", "(.tele TheBlackMorass)")
local ddQuick = Drop(RX2 + (Q3 + 4) * 2, 0, Q3 - 34, function()
    for _, q in ipairs({ { "Святилище Ремула", "ShrineOfRemulos" }, { "Лунная поляна", "Moonglade" },
        { "Кузня Душ", "TheForgeOfSoulsInstance" }, { "GM-остров", "GMIsland" } }) do
        DropItem(q[1], false, function() Send(".tele " .. q[2]) end)
    end
end)
UIDropDownMenu_SetText(ddQuick, "Ещё…")

-- мои координаты
Header("Мои координаты", RX2, -36, RW)
local posText = Label("Нажми «Обновить».", RX2, -56, "GameFontHighlight", RW)
posText:SetHeight(30); posText:SetJustifyV("TOP")
local posFormat = "plain"
local function PosString()
    local p = lastPos
    if not p then return nil end
    if posFormat == "lua" then
        return string.format("{ map = %s, x = %s, y = %s, z = %s, o = %s }", p.map, p.x, p.y, p.z, p.o)
    end
    return string.format("map %s  x %s  y %s  z %s  o %s  (зона %s)", p.map, p.x, p.y, p.z, p.o, p.zone)
end
ShowPos = function()
    local p = lastPos
    if not p then return end
    posText:SetText(string.format("x %s  y %s  z %s  o %s|nкарта %s, зона %s", p.x, p.y, p.z, p.o, p.map, p.zone))
end
local R3 = math.floor((RW - 8) / 3)
Btn("Обновить", R3, RX2, -90, function() Scene("where") end, "Мои координаты", "(.scene where)")
Btn("В чат", R3, RX2 + R3 + 4, -90, function()
    local t = PosString()
    if t then ChatFrame_OpenChat(t) end
end, "Копировать в чат", "Вставит координаты в строку чата: выдели и Ctrl+C, или отправь себе.")
local bFmt
bFmt = Btn("Как текст", R3, RX2 + (R3 + 4) * 2, -90, function()
    posFormat = (posFormat == "plain") and "lua" or "plain"
    bFmt:SetText(posFormat == "plain" and "Как текст" or "Как Lua")
end, "Формат для «В чат»", "Текстом или таблицей Lua (для кода).")

-- свои точки (имена запоминаются в аддоне)
Header("Свои точки", RX2, -126, RW)
local myList
local function MyTeles()
    if not DB then return {} end
    DB.myTeles = DB.myTeles or {}
    return DB.myTeles
end
myList = List(RX2, -146, RW, 10, function(r) Send(".tele " .. r.name); myList.sel = r.name; myList:Refresh() end, function(r)
    return r.name, r.name == myList.sel, "INV_Misc_Rune_01"
end)
local eNewTele = Edit(RW - 136, RX2, -352, "", "Имя точки", "Латиницей, без пробелов.")
Btn("+ Сохранить здесь", 124, RX2 + RW - 124, -352, function()
    local name = Val(eNewTele):gsub("%s", "_")
    if name == "" then return end
    Send(".tele add " .. name)
    local list = MyTeles()
    table.insert(list, { name = name })
    myList:Set(list)
    eNewTele:SetText("")
end, "Сохранить это место", "Новая точка телепорта на твоём месте (.tele add имя).")
Btn("Удалить выбранную", RW, RX2, -378, function()
    local name = myList.sel
    if not name then return end
    Confirm("Удалить точку телепорта «" .. name .. "»?\n(.tele del " .. name .. ")", function()
        Send(".tele del " .. name)
        local list = MyTeles()
        for i = #list, 1, -1 do if list[i].name == name then table.remove(list, i) end end
        myList.sel = nil
        myList:Set(list)
    end)
end, "Удалить точку", "Удалить выбранную свою точку (.tele del имя), с подтверждением.")

RefreshTele = function()
    teleSummary:SetText(#teles == 0 and "Ничего не найдено" or
        string.format("Найдено: %d%s. Клик — перенестись", #teles, #teles >= 300 and "+ (уточни поиск)" or ""))
    teleList.offset = 0
    teleList:Set(teles)
    myList:Set(MyTeles())
end
OnTab.tele = function() if #teles == 0 then Scene("telelist") end; myList:Set(MyTeles()) end
end

------------------------------------------------------------------------
-- Раздел «Сервис»: блоки Игрок, Сервер, Окно
------------------------------------------------------------------------
do
cur = pages.tools
local function Block(x, y, w, h, titleText)
    local b = CreateFrame("Frame", nil, pages.tools)
    b:SetPoint("TOPLEFT", pages.tools, "TOPLEFT", x, y)
    b:SetWidth(w); b:SetHeight(h)
    b:SetBackdrop(PANEL)
    local pt = b:CreateTexture(nil, "BACKGROUND")
    pt:SetTexture(AF .. "UI-Achievement-Parchment-Horizontal")
    pt:SetPoint("TOPLEFT", b, "TOPLEFT", 4, -4); pt:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -4, 4)
    pt:SetAlpha(0.6)
    local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -10)
    t:SetText(titleText)
    cur = b
    return b
end
local BW = math.floor((CW - 12) / 2)
local B2 = math.floor((BW - 30) / 2)
Block(0, 0, CW, 140, "Игрок (выбранный в цель или ты сам)")
Btn("Пройти главы заново", B2, 12, -34, function()
    Confirm("Сбросить главы? Пролог останется пройденным.\n(.progress chapters)", function() Send(".progress chapters"); Later(3, ChapterDump) end)
end, "Пройти главы заново", "Команда: .progress chapters. С подтверждением.")
Btn("Сбросить всё (с пролога)", B2, 12 + B2 + 6, -34, function()
    Confirm("Сбросить весь прогресс Хроник с самого пролога?\n(.progress all)", function() Send(".progress all"); Later(3, ChapterDump) end)
end, "Сбросить всё", "Команда: .progress all. С подтверждением.")
Btn("Пролог за Орду", B2, 12, -64, function() Send(".prologue horde") end, "Пролог за Орду", "Команда: .prologue horde")
Btn("Пролог за Альянс", B2, 12 + B2 + 6, -64, function() Send(".prologue alliance") end, "Пролог за Альянс", "Команда: .prologue alliance")
local B3w = math.floor((CW - 36) / 3)
Btn("Тест за Орду", B3w, 12, -94, function() Send(".chapter as horde") end, "Тест за Орду",
    "Ты на стороне Орды до выхода из игры: NPC Орды не нападают, враги главы — да (.chapter as horde). «К началу главы» включает это само.")
Btn("Тест за Альянс", B3w, 12 + B3w + 6, -94, function() Send(".chapter as alliance") end, "Тест за Альянс", "(.chapter as alliance)")
Btn("Своя фракция", B3w, 12 + (B3w + 6) * 2, -94, function() Send(".chapter as off") end, "Своя фракция", "Вернуть свою сторону (.chapter as off). Выход из игры тоже возвращает.")

Block(0, -152, BW, 150, "Сервер")
Btn("Проверить сервер", BW - 24, 12, -34, function() Send(".chron") end, "Проверить сервер", "Какая версия кода загружена, работают ли главы (.chron).")
Btn("Перечитать сюжеты", BW - 24, 12, -60, function() Send(".story reload"); Later(1.5, ChapterDump) end,
    "Перечитать сюжеты", "Заново прочитать файлы .story без reload ale (.story reload).")
Label("|cff999999Команды «не существует»? На сервере: cd ~/wot && git pull, в консоли worldserver: reload ale.|r", 12, -92, nil, BW - 24)

Block(BW + 12, -152, BW, 150, "Окно")
Btn("Сбросить положение", BW - 24, 12, -34, function()
    f:ClearAllPoints(); f:SetPoint("CENTER", UIParent, "CENTER", 0, 0); SetScale(1)
    if DB then DB.pos = nil end
end, "Сбросить окно", "В центр экрана, обычный размер.")
local W2 = math.floor((BW - 30) / 2)
Btn("Мельче", W2, 12, -60, function() SetScale(f:GetScale() - 0.1) end, "Мельче", "Как A− в шапке.")
Btn("Крупнее", W2, 12 + W2 + 6, -60, function() SetScale(f:GetScale() + 0.1) end, "Крупнее", "Как A+ в шапке.")
Label("|cff999999Аддон обновляется отдельно: скачай в веб-панели («Аддон»), замени папку Interface\\AddOns\\ChroniclesEditor и /reload.|r", 12, -92, nil, BW - 24)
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
            name = p[9] or "", cast = p[10] or "0", castTarget = p[11] or "soul", castEvery = p[12] or "0",
            act = p[13] or "stand", path = tonumber(p[14]) or 0, run = p[15] == "1", faction = p[16] or "35",
            react = p[17] or "passive", target = p[18] or "", radius = p[19] or "8", low = tonumber(p[20]) })
    elseif kind == "obj" then
        table.insert(state.pending, { kind = "obj", i = tonumber(p[2]), entry = p[3], dist = p[4] or "?" })
    elseif kind == "end" then
        state.rows = state.pending
        state.pending = {}
        Refresh()
    elseif kind == "pos" then
        lastPos = { map = p[2], x = p[3], y = p[4], z = p[5], o = p[6], zone = p[7] }
        ShowPos()
    elseif kind == "tele" then
        table.insert(telesPending, { name = p[2], map = p[3], mapName = p[4] or "" })
    elseif kind == "teles" then
        teles = telesPending
        telesPending = {}
        RefreshTele()
    elseif kind == "rt" then
        table.insert(route.pending, { section = p[3], title = p[4], map = p[5] or "", ok = p[6] == "1", canGo = p[7] == "1", note = p[8] or "" })
    elseif kind == "rtend" then
        route.waiting = false
        route.head:SetText("")
        route.items, route.pending = route.pending, {}
        RefreshRoute()
    elseif kind == "rtcur" then
        route.cur = tonumber(p[2]) or 0
        if DB then DB.routeCur = route.cur end
        RefreshRoute()
    elseif kind == "chl" then
        table.insert(chap.listPending, { id = p[2], title = p[3], team = p[4], level = tonumber(p[5]),
            set = tonumber(p[6]), total = tonumber(p[7]), map = p[8], done = p[9] == "1" })
    elseif kind == "chlend" then
        chap.waiting = false
        chap.list, chap.listPending = chap.listPending, {}
        RefreshChap()
    elseif kind == "chnone" then
        chap.id = nil; chap.pts = {}; chap.npcs = {}; chap.scenes = {}; chap.stages = {}; chap.stageInfo = {}
        RefreshChap()
    elseif kind == "chap" then
        chap.id, chap.title, chap.team, chap.map, chap.scene = p[2], p[3], p[4], p[5], p[6]
        chap.sceneExists, chap.stage = p[7] == "1", p[8]
        chap.ptsPending, chap.npcsPending, chap.scenesPending, chap.stagePending = {}, {}, {}, {}
    elseif kind == "cpt" and chap.ptsPending then
        table.insert(chap.ptsPending, { name = p[2], set = p[3] == "1", desc = p[4] or "", dist = p[5] or "", r = p[6] or "" })
    elseif kind == "cnpc" and chap.npcsPending then
        table.insert(chap.npcsPending, { tag = p[2], entry = p[3], desc = p[4] or p[2] })
    elseif kind == "cscn" and chap.scenesPending then
        chap.scenesPending[p[2]] = p[3] == "1"
    elseif kind == "cst" and chap.stagePending then
        local pts = {}
        for n in (p[4] or ""):gmatch("[^,]+") do pts[#pts + 1] = n end
        table.insert(chap.stagePending, { id = p[2], title = p[3] or "", pts = pts })
    elseif kind == "chend" then
        chap.stageInfo, chap.stagePending = chap.stagePending or {}, nil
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
        RefreshFiles()
    end
end

-- Ответы сервера для полосы внизу: строки глав, сцен и ошибок
local WATCH = { "%[Глава%]", "%[Ошибка%]", "%[Сцена%]", "%[Сюжет%]", "%[Хроники%]", "не существует", "does not exist" }
local function Watch(msg)
    for _, pat in ipairs(WATCH) do
        if msg:find(pat) then lastMsg:SetText(msg); return end
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_SYSTEM")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_TARGET_CHANGED")
ev:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        ChroniclesEditorDB = ChroniclesEditorDB or {}
        DB = ChroniclesEditorDB
        if DB.scene then eScene:SetText(DB.scene) end
        if DB.chapter then chap.id = DB.chapter end
        if DB.routeCur then route.cur = DB.routeCur; route.sel = DB.routeCur end
        if DB.scale then f:SetScale(DB.scale) end
        ShowSub(DB.sub or "look")
        if DB.pos then
            f:ClearAllPoints()
            f:SetPoint(DB.pos[1], UIParent, DB.pos[2], DB.pos[3], DB.pos[4])
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        -- взял NPC сцены в цель — он выбирается в билдере (номер существа = последние 6 цифр GUID)
        local g = UnitGUID("target")
        local low = g and tonumber(g:sub(-6), 16)
        if low and state.id then
            for _, r in ipairs(state.rows) do
                if r.kind == "npc" and r.low == low then
                    if state.selKind == "npc" and state.selI == r.i then Refresh() else Do("pick npc " .. r.i) end
                    break
                end
            end
        end
    elseif event == "CHAT_MSG_SYSTEM" and type(arg1) == "string" then
        if arg1:sub(1, 5) == "[SCN]" then OnScn(arg1:sub(6)) else Watch(arg1) end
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
    if f:IsShown() then f:Hide() elseif mini:IsShown() then mini:Hide(); f:Show() else f:Show() end
end

ShowSub("look")
Refresh()
RefreshFiles()
RefreshTele()
RefreshChap()
RefreshRoute()
