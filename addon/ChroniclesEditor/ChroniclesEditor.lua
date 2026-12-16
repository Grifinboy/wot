--[[
  Хроники Азерота — «Мастерская»: билдер сцен и глав (WoW 3.3.5a, только для GM).
  Кнопки отправляют серверу команды .scene / .chapter / .route / .tele ..., а списки строятся по
  служебным ответам сервера [SCN]... (они спрятаны из чата). Открыть / закрыть: /builder (или /sb)

  Окно:
    слева  — разделы: Путь, Глава, Сцена, Телепорт, Сервис, Армори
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
local mini -- свёрнутая панель (ниже)
cur = f
Btn("A−", 30, W - 150, -26, function() SetScale(f:GetScale() - 0.1) end, "Мельче", "Уменьшить окно билдера.")
Btn("A+", 30, W - 118, -26, function() SetScale(f:GetScale() + 0.1) end, "Крупнее", "Увеличить окно билдера.")
Btn("_", 26, W - 84, -26, function() f:Hide(); mini:Show(); if DB then DB.mini = true end end,
    "Свернуть", "Оставить маленькую панель запуска главы. Развернуть — кнопкой на ней или /sb.")

local function UpdateContext()
    local parts = {}
    if chap.id then
        local run = (chap.stage and chap.stage ~= "") and ("|cff88ff88этап «" .. chap.stage .. "»|r") or "|cff999999не запущена|r"
        parts[#parts + 1] = "Глава: |cffffffff" .. (chap.title or chap.id) .. "|r, " .. run
    else
        parts[#parts + 1] = "Глава: |cff999999не выбрана|r"
    end
    parts[#parts + 1] = "Сцена: " .. (state.id and ("|cffffffff" .. state.id .. "|r") or "|cff999999не открыта|r")
    ctxText:SetText(table.concat(parts, "    "))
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
local function RunButtons(parent, x, y, small)
    local w = small and 52 or 92
    Btn(small and "Пуск" or "Запустить", w, x, y, function() Chapter("test" .. ChapArg()); Later(4, ChapterDump) end,
        "Запустить главу", "Перенесёт к началу выбранной главы и запустит её (.chapter test). Для боя — .gm off.", parent)
    Btn("Заново", w, x + w + 4, y, function() Chapter("restart"); Later(2, ChapterDump) end,
        "Заново", "Перезапустить главу, где ты стоишь, с начала: убрать волны, расставить NPC (.chapter restart).", parent)
    Btn("Стоп", w, x + (w + 4) * 2, y, function() Chapter("stop"); Later(0.7, ChapterDump) end,
        "Стоп", "Остановить главу, где ты стоишь (.chapter stop).", parent)
    if not small then
        Btn("Статус", w, x + (w + 4) * 3, y, function() Chapter("status"); Later(0.7, ChapterDump) end,
            "Статус", "Этап, волны, кого ждёт глава (.chapter status).", parent)
        Btn("Союзники", w, x + (w + 4) * 4, y, function() Chapter("allies") end,
            "Союзники", "Кто из NPC дерётся, их сторона, в бою ли и где ближайший враг (.chapter allies).", parent)
        Btn("Очистить", w, x + (w + 4) * 5, y, function() Chapter("clear") end,
            "Очистить", "Убрать всё, что осталось от главы рядом (после reload ale), (.chapter clear).", parent)
    end
end
RunButtons(bar, 8, -6)
local lastMsg = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
lastMsg:SetPoint("TOPLEFT", bar, "TOPLEFT", 10, -34)
lastMsg:SetWidth(W - 48)
lastMsg:SetJustifyH("LEFT")
lastMsg:SetText("|cff999999Здесь будет последний ответ сервера.|r")

-- Свёрнутая панель
mini = CreateFrame("Frame", "ChroniclesEditorMini", UIParent)
mini:SetWidth(250)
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
RunButtons(mini, 8, -9, true)
Btn("Окно", 60, 182, -9, function() mini:Hide(); f:Show(); if DB then DB.mini = false end end,
    "Развернуть", "Открыть билдер целиком.", mini)

------------------------------------------------------------------------
-- Раздел «Путь»
------------------------------------------------------------------------
cur = pages.route
local RefreshRoute
local routeHead = Label("Все места по порядку сюжета. Клик — выбрать, второй клик — перенестись.", 0, 0, nil, CW)
route.head = routeHead
local function RouteGo(i)
    if not route.items[i] then return end
    route.sel = i
    Send(".route go " .. i)
    RefreshRoute()
end
local routeList = List(0, -18, CW, 17, function(it, idx)
    if route.sel == idx then RouteGo(idx) else route.sel = idx; RefreshRoute() end
end, function(it, idx)
    local items = route.items
    local head = (idx == 1 or items[idx - 1].section ~= it.section) and ("|cffffd100" .. it.section .. "|r · ") or "    "
    local tail = it.ok and ("  |cff999999" .. it.map .. "|r") or ("  |cffff6060" .. it.note .. "|r")
    local here = (idx == route.cur) and "|cff88ff88> |r" or ""
    return here .. idx .. ". " .. head .. it.title .. tail, idx == route.sel
end)
local routeNow = Label("", 0, -350, "GameFontHighlight", CW)
local function Step(dir)
    local i = (route.cur > 0 and route.cur or route.sel) + dir
    while route.items[i] and not route.items[i].canGo do i = i + dir end
    if route.items[i] then routeList:Show(i); RouteGo(i) end
end
Btn("<< Назад", 110, 0, -372, function() Step(-1) end, "Назад", "К предыдущему месту сюжета.")
Btn("Перейти", 110, 116, -372, function() if route.sel > 0 then RouteGo(route.sel) end end, "Перейти", "К выбранному месту (.route go N).")
Btn("Далее >>", 110, 232, -372, function() Step(1) end, "Далее", "К следующему месту сюжета.")
Btn("Обновить", 90, CW - 90, -372, function() Send(".route") end, "Обновить", "Заново запросить список мест (.route).")

RefreshRoute = function()
    routeList:Set(route.items)
    local c = route.items[route.cur]
    routeNow:SetText(c and ("Сейчас: " .. route.cur .. ". " .. c.section .. " · " .. c.title) or "Нажми «Далее», чтобы начать с первого места")
end
OnTab.route = function()
    route.waiting = true
    Send(".route")
    Later(3, function() if route.waiting then routeHead:SetText(NO_SERVER) end end)
end

------------------------------------------------------------------------
-- Раздел «Глава»
------------------------------------------------------------------------
cur = pages.chap
local RefreshChap
local TEAM_TITLE = { alliance = "Альянс", horde = "Орда" }
local ptList, npcBtns, scnBtns = nil, {}, {}

ChapterDump = function()
    chap.waiting = true
    Chapter("dump" .. ChapArg())
    Later(3, function() if chap.waiting and chap.head then chap.head:SetText(NO_SERVER) end end)
end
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
local function ChapLabel(c) return (c.level and c.level > 0 and ("ур. " .. c.level .. " — ") or "") .. c.title end

-- Выбор главы: фракция → глава (по уровню) → «Загрузить» (перенос к началу + сцена главы в редактор)
local ddTeam = Drop(0, 0, 80, function()
    for _, team in ipairs({ "alliance", "horde" }) do
        DropItem(TEAM_TITLE[team], chap.team_pick == team, function()
            chap.team_pick = team
            if DB then DB.chapTeam = team end
            chap.pick = nil
            RefreshChap()
        end)
    end
end)
local ddChap = Drop(112, 0, 170, function()
    for _, c in ipairs(ChapOfTeam(chap.team_pick or "horde")) do
        DropItem(ChapLabel(c), chap.pick == c.id, function() chap.pick = c.id; RefreshChap() end)
    end
end)
local function OpenChapScene()
    if not chap.scene then return end
    if chap.sceneExists then Do("edit " .. chap.scene) else Do("new " .. chap.scene) end
end
Btn("Загрузить", 90, 330, 0, function()
    local list = ChapOfTeam(chap.team_pick or "horde")
    local id = chap.pick or (list[1] and list[1].id)
    if not id then return end
    chap.id, chap.sel = id, nil
    if DB then DB.chapter = id end
    Chapter("go " .. id)
    Later(1.5, ChapterDump)
    chap.openScene = true
    Later(3.5, function()
        if chap.openScene and chap.scene then chap.openScene = false; OpenChapScene() end
    end)
end, "Загрузить главу", "Перенесёт к началу главы и откроет её сцену для правки (.chapter go).")

local chapHead = Label("Глава не выбрана", 0, -30, "GameFontHighlight", CW)
chap.head = chapHead
local chapState = Label("", 0, -46, nil, CW)

-- Левая колонка: точки
Header("Точки главы", 0, -68)
ptList = List(0, -88, COL, 12, function(pt)
    chap.sel = pt.name
    if pt.set and chap.selClicked == pt.name then Chapter("goto " .. pt.name); AfterChange() end
    chap.selClicked = pt.name
    RefreshChap()
end, function(pt)
    local extra = pt.set and ("  |cff999999" .. (pt.dist ~= "" and (pt.dist .. " м") or "") .. "|r") or "  |cffff6060не поставлена|r"
    return pt.name .. extra, pt.name == chap.sel, pt.set and "INV_Misc_Map_01" or "INV_Misc_QuestionMark"
end)
local ptDesc = Label("Клик — выбрать, второй клик — перенестись.", 0, -330, nil, COL)
local function WithPoint(fn) return function() if chap.sel then fn(chap.sel) end end end
local eRad = Edit(28, COL - 36, -350, "6", "Радиус точки", "Метры: насколько близко подойти, чтобы точка сработала.")
Label("r", COL - 44, -354)
Btn("Поставить здесь", 112, 0, -350, WithPoint(function(n)
    Chapter("point " .. n .. " " .. (tonumber(Val(eRad)) or 6)); AfterChange()
end), "Поставить точку здесь", "Выбранная точка встанет туда, где ты стоишь (.chapter point имя радиус).")
Btn("Туда", 60, 116, -350, WithPoint(function(n) Chapter("goto " .. n); AfterChange() end),
    "Перенестись", "Перенестись к выбранной точке (.chapter goto).")
local bPtDel = ConfirmBtn("Удалить", COL, 0, -374, WithPoint(function(n) Chapter("delpoint " .. n); AfterChange() end),
    "Удалить точку", "Удалить выбранную точку из файла (.chapter delpoint).")

-- Правая колонка: сцена главы, NPC, тест
local RX = COL + 12
Header("Сцена главы", RX, -68)
local scnText = Label("", RX, -88, nil, COL)
local bOpenScene = Btn("Открыть", 76, RX, -104, function() OpenChapScene(); ShowTab("scene") end,
    "Открыть сцену главы", "Расстановка союзников главы. Откроется раздел «Сцена».")
Btn("Сохранить", 80, RX + 80, -104, function() Do("save"); AfterChange() end, "Сохранить сцену", "Записать расстановку в файл (.scene save).")
Btn("Убрать", 70, RX + 164, -104, function() Do("stop") end, "Убрать черновик", "Убрать NPC черновика из мира (.scene stop). Файл не меняется.")
Label("Поставить NPC главы на моё место:", RX, -134)
for i = 1, 6 do
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    npcBtns[i] = Btn("", math.floor((COL - 4) / 2), RX + col * (math.floor((COL - 4) / 2) + 4), -150 - row * 24, function(self)
        if self.value then Do("npc " .. self.value.entry .. " " .. self.value.tag) end
    end, "NPC главы", "Поставить NPC с меткой главы туда, где ты стоишь (.scene npc entry метка). Сначала открой сцену главы.")
    npcBtns[i]:Hide()
end
for i = 1, 2 do
    scnBtns[i] = Btn("", COL, RX, -226 - (i - 1) * 24, function(self)
        if self.value then Do((chap.scenes[self.value] and "edit " or "new ") .. self.value); ShowTab("scene") end
    end, "Доп. сцена главы", "Например, лагерь, который появляется по ходу главы.")
    scnBtns[i]:Hide()
end

Header("Тест с этапа", RX, -282)
local ddStage = Drop(RX, -302, 110, function()
    for _, st in ipairs(chap.stages) do
        DropItem(st, chap.stagePick == st, function() chap.stagePick = st; RefreshChap() end)
    end
end)
Btn("Тест", 60, RX + 146, -302, function()
    if chap.stagePick then Chapter("test" .. ChapArg() .. " " .. chap.stagePick); Later(4, ChapterDump) end
end, "Тест с этапа", "Перенесёт к месту этапа и запустит главу сразу с него (.chapter test глава этап).")
Btn("Проверить главу", COL, RX, -330, function() Chapter("check" .. ChapArg()) end,
    "Проверить главу", "Каких точек, сцен и NPC не хватает (.chapter check).")
Label("|cff999999Для боя выключи режим GM: .gm off|r", RX, -360, nil, COL)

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
    UIDropDownMenu_SetText(ddTeam, TEAM_TITLE[chap.team_pick] or "Фракция")
    local pickC
    for _, c in ipairs(chap.list) do if c.id == (chap.pick or chap.id) and c.team == chap.team_pick then pickC = c end end
    UIDropDownMenu_SetText(ddChap, pickC and ChapLabel(pickC) or (#ChapOfTeam(chap.team_pick) > 0 and "Выбери главу" or "Нет глав"))
    local hasStage = false
    for _, st in ipairs(chap.stages) do if st == chap.stagePick then hasStage = true end end
    if not hasStage then chap.stagePick = chap.stages[1] end
    UIDropDownMenu_SetText(ddStage, chap.stagePick or "—")
    if not chap.id then
        chapHead:SetText("Выбери фракцию и главу и нажми «Загрузить»")
        chapState:SetText("")
    else
        local set = 0
        for _, pt in ipairs(chap.pts) do if pt.set then set = set + 1 end end
        chapHead:SetText(string.format("%s  |cff999999(%s, карта %s)|r", chap.title or chap.id, chap.team == "horde" and "Орда" or "Альянс", chap.map or "?"))
        chapState:SetText(string.format("Точек поставлено: %d из %d.   %s", set, #chap.pts,
            (chap.stage and chap.stage ~= "") and ("|cff88ff88Идёт, этап «" .. chap.stage .. "»|r") or "Не запущена"))
    end
    ptList:Set(chap.pts)
    local selPt
    for _, pt in ipairs(chap.pts) do if pt.name == chap.sel then selPt = pt end end
    ptDesc:SetText(selPt and ("|cffffffff" .. selPt.name .. "|r — " .. selPt.desc .. (selPt.set and (", r " .. selPt.r) or ", |cffff6060не поставлена|r"))
        or "Клик — выбрать, второй клик — перенестись.")
    scnText:SetText(chap.scene and (chap.scene .. (chap.sceneExists and "  |cff88ff88есть|r" or "  |cffff6060ещё нет|r")) or "—")
    bOpenScene:SetText(chap.sceneExists and "Открыть" or "Создать")
    Fill(npcBtns, chap.npcs, function(v) return v.desc end)
    local extra = {}
    for id in pairs(chap.scenes) do extra[#extra + 1] = id end
    table.sort(extra)
    Fill(scnBtns, extra, function(id) return (chap.scenes[id] and "Доп. сцена: " or "Создать: ") .. id end)
    UpdateContext()
end
OnTab.chap = ChapterDump

------------------------------------------------------------------------
-- Раздел «Сцена»: слева сцены и элементы, справа свойства выбранного
------------------------------------------------------------------------
cur = pages.scene
-- Три колонки: список сцены | 3D-просмотр | свойства выбранного
local LC = 210
local MX, MW = LC + 8, 170
local IX = MX + MW + 8
local IC = CW - IX
local Refresh, RefreshFiles

-- Слева сверху: какая сцена
local eScene = Edit(LC - 64, 0, 0, "prologue_horde", "Имя сцены", "Латиницей, без пробелов. Выбери из списка ниже или впиши новое.")
local ddFiles = Drop(LC - 40, 0, 20, function()
    for _, r in ipairs(files) do
        DropItem(string.format("%s  |cff999999(NPC %s, карта %s)|r", r.id, r.npcs, r.map), r.id == fileSel, function()
            fileSel = r.id
            eScene:SetText(r.id)
            RefreshFiles()
        end)
    end
end)
local function SceneName() return Val(eScene) end
local B4 = math.floor((LC - 9) / 4)
Btn("Открыть", B4, 0, -24, function() Do("edit " .. SceneName()) end, "Открыть сцену", "Поставить NPC сцены в мир для правки (.scene edit).")
Btn("Новая", B4, B4 + 3, -24, function() Do("new " .. SceneName()) end, "Новая сцена", "Создать сцену с этим именем. Точка души сцены = где ты стоишь (.scene new).")
Btn("Сохр.", B4, (B4 + 3) * 2, -24, function() Do("save") end, "Сохранить", "Записать расстановку в файл (.scene save).")
Btn("Закрыть", B4, (B4 + 3) * 3, -24, function() Do("stop") end, "Закрыть", "Убрать NPC черновика из мира, файл не меняется (.scene stop).")

-- Что ещё сделать со сценой (выпадающее меню)
local sceneMore = {
    { "Телепорт к сцене", function(id) Scene("goto " .. id) end },
    { "Показать на 60 с", function(id) Scene("play " .. id) end },
    { "Перенести сюда (вокруг меня)", function(id) Do("moveto " .. id) end },
    { "Душа сцены стоит здесь", function() Do("anchor") end },
    { "Очистить вокруг (временные NPC)", function() Do("clear") end },
    { "Пролог за Орду", function() Send(".prologue horde") end },
    { "Пролог за Альянс", function() Send(".prologue alliance") end },
}
local ddMore = Drop(0, -50, LC - 32, function()
    for _, m in ipairs(sceneMore) do
        DropItem(m[1], false, function() m[2](SceneName()) end)
    end
end)

local summary = Label("Сцена не открыта", 0, -80, "GameFontNormal", LC)
local function Describe(r, long)
    if r.kind == "npc" then
        local s = string.format("%d. %s", r.i, r.name ~= "" and r.name or ("NPC " .. r.entry))
        if r.tag ~= "" then s = s .. " |cff88ff88[" .. r.tag .. "]|r" end
        if r.act and r.act ~= "stand" then s = s .. " |cff66ccff" .. r.act .. "|r" end
        if r.faction and r.faction ~= "35" then s = s .. " |cffff6060ф" .. r.faction .. "|r" end
        if long then
            s = s .. "  entry " .. r.entry
            if r.display ~= "" then s = s .. ", модель " .. r.display end
            if tonumber(r.scale) and tonumber(r.scale) ~= 1 then s = s .. ", размер " .. r.scale end
            if r.emote ~= "0" then s = s .. ", аним. " .. r.emote end
            if r.cast ~= "0" then s = s .. ", каст " .. r.cast .. (r.castTarget == "self" and " на себя" or " на душу") end
        end
        return s .. "  |cff999999" .. r.dist .. " м|r"
    end
    return string.format("%d. Объект %s  |cff999999%s м|r", r.i, r.entry, r.dist)
end
local ACT_ICON = { stand = "Ability_Warrior_DefensiveStance", wander = "Ability_Tracking", patrol = "Ability_Rogue_Sprint",
    walk = "Spell_Nature_Swiftness", follow = "Ability_Hunter_BeastCall", attack = "Ability_Warrior_Charge" }
local elemList = List(0, -98, LC, 12, function(r) Do("pick " .. r.kind .. " " .. r.i) end, function(r)
    local icon = r.kind == "obj" and "INV_Misc_Bag_10" or ((r.faction ~= "35" and r.act == "stand") and "Ability_Warrior_OffensiveStance" or ACT_ICON[r.act or "stand"])
    return Describe(r), r.kind == state.selKind and r.i == state.selI, icon
end)

-- Слева снизу: поставить
Header("Поставить", 0, -354)
local eEntry = Edit(56, 0, -374, "3030", "Entry NPC", "Номер существа. Найти — в «Армори» (вкладка NPC).")
local eTag = Edit(56, 64, -374, "", "Метка", "Необязательно. По метке глава узнаёт NPC: grosh, warrior…")
Btn("NPC", 50, 132, -374, function()
    local tag = Val(eTag)
    Do("npc " .. Val(eEntry) .. (tag ~= "" and (" " .. tag) or ""))
end, "Поставить NPC", "На твоё место, лицом туда же, куда смотришь ты (.scene npc entry метка).")
local eCount = Edit(22, 0, -398, "8", "Сколько в круге", "")
Label("шт   r", 32, -402)
local eRadius = Edit(22, 60, -398, "10", "Радиус круга, м", "")
Label("аним.", 94, -402)
local eRingEmote = Edit(30, 124, -398, "468", "Анимация в круге", "468 — руки вверх, 0 — без анимации.")
Btn("ОК", 34, LC - 34, -398, function()
    Do("ring " .. Val(eEntry) .. " " .. Val(eCount) .. " " .. Val(eRadius) .. " " .. Val(eRingEmote))
end, "Поставить круг", "Круг NPC вокруг тебя (.scene ring entry шт радиус анимация).")

-- В середине: 3D-просмотр выбранного NPC (модель шаблона существа; поворот — мышью или стрелками)
cur = pages.scene
Header("Просмотр", MX, 0, MW)
local mbox = CreateFrame("Frame", nil, pages.scene)
mbox:SetPoint("TOPLEFT", pages.scene, "TOPLEFT", MX, -20)
mbox:SetWidth(MW); mbox:SetHeight(300)
mbox:SetBackdrop(PANEL)
mbox:SetBackdropColor(0, 0, 0, 0.7)
local model = CreateFrame("PlayerModel", "ChroniclesEditorModel", mbox)
model:SetPoint("TOPLEFT", mbox, "TOPLEFT", 4, -4)
model:SetPoint("BOTTOMRIGHT", mbox, "BOTTOMRIGHT", -4, 4)
model.facing = 0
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
local modelName = Label("", MX, -324, "GameFontHighlight", MW)
modelName:SetJustifyH("CENTER")
local modelNote = Label("", MX, -340, "GameFontDisableSmall", MW)
modelNote:SetJustifyH("CENTER")
Btn("<", 40, MX, -364, function() model.facing = model.facing + 0.4; model:SetFacing(model.facing) end, "Повернуть", "Модель в окне, не NPC в мире.")
Btn(">", 40, MX + MW - 40, -364, function() model.facing = model.facing - 0.4; model:SetFacing(model.facing) end, "Повернуть", "Модель в окне, не NPC в мире.")
local modelEntry
local function ShowModel(r)
    if not r or r.kind ~= "npc" then
        model:ClearModel(); modelEntry = nil
        modelName:SetText(r and ("Объект " .. r.entry) or "")
        modelNote:SetText(r and "объект в окне не показывается" or "выбери NPC")
        return
    end
    modelName:SetText(r.name ~= "" and r.name or ("NPC " .. r.entry))
    modelNote:SetText("entry " .. r.entry .. (r.display ~= "" and ", своя модель видна только в мире" or ""))
    if modelEntry ~= r.entry then
        modelEntry = r.entry
        model:ClearModel()
        local ok = pcall(model.SetCreature, model, tonumber(r.entry))
        if not ok then modelNote:SetText("клиент ещё не знает этого NPC: подойди к нему") end
        model.facing = 0.6
        model:SetFacing(model.facing)
    end
end

-- Справа: выбранное
cur = pages.scene
Header("Выбранное", IX, 0)
local selText = Label("ничего не выбрано", IX, -20, "GameFontHighlightSmall", IC)
selText:SetHeight(28)
selText:SetJustifyV("TOP")
Btn("Ближайший", 80, IX, -50, function() Do("sel") end, "Выбрать ближайшего", "Ближайший к тебе NPC или объект сцены (.scene sel).")
Btn("Сюда", 54, IX + 82, -50, function() Do("move") end, "Сюда", "Переставить выбранного на твоё место (.scene move).")
Btn("Ко мне", 60, IX + 138, -50, function() Do("face") end, "Лицом ко мне", "Повернуть выбранного к тебе (.scene face).")
ConfirmBtn("Удалить", IC - 200, IX + 200, -50, function() Do("del") end, "Удалить", "Убрать выбранного из сцены (.scene del).")

-- Свойства выбранного — три вкладки: Вид, Поведение, Сдвиг
local subs, subBtns = {}, {}
local function Sub(key, dy)
    local fr = CreateFrame("Frame", nil, pages.scene)
    fr:SetPoint("TOPLEFT", pages.scene, "TOPLEFT", 0, dy)
    fr:SetWidth(CW)
    fr:SetHeight(300)
    fr:Hide()
    subs[key] = fr
    return fr
end
local function ShowSub(key)
    for k, fr in pairs(subs) do
        if k == key then fr:Show() else fr:Hide() end
        subBtns[k]:SetText(k == key and ("|cffffffff" .. subBtns[k].title .. "|r") or subBtns[k].title)
    end
    if DB then DB.sub = key end
end
local SUBS = { { "look", "Вид", "Имя, метка, модель, размер, анимация, каст." },
    { "act", "Поведение", "Стоит, бродит, патруль по точкам, идёт за тобой, нападает. Сторона и реакция." },
    { "move", "Сдвиг", "Подвинуть и повернуть выбранного стрелками." } }
for i, sb in ipairs(SUBS) do
    local w = math.floor((IC - 8) / 3)
    subBtns[sb[1]] = Btn(sb[2], w, IX + (i - 1) * (w + 4), -76, function() ShowSub(sb[1]) end, sb[2], sb[3])
    subBtns[sb[1]].title = sb[2]
end

cur = Sub("look", -28)
local FL = 62 -- ширина подписей
local eName, eSub
local function SetName()
    local name, sub = Val(eName), Val(eSub)
    if name ~= "" then Do("name " .. name .. (sub ~= "" and (" ; " .. sub) or "")) end
end
eName = Field("Имя", IX, -78, FL, IC - FL - 50, "", SetName, "Имя", "Имя над головой (.scene name Имя ; Подпись).")
eSub = Field("Подпись", IX, -102, FL, IC - FL - 50, "", SetName, "Подпись", "Строка под именем, например <Сотник>. Пусто — без подписи.")
local eSelTag = Field("Метка", IX, -126, FL, 70, "", function(v) Do("tag " .. v) end, "Метка", "По метке глава находит NPC (.scene tag).")
local eModel = Field("Модель", IX, -150, FL, 70, "", function(v) Do("model " .. v) end, "Модель (display id)", "Внешний вид. Найти можно в «Армори» → NPC (.scene model).")
local eScale = Field("Размер", IX, -174, FL, 70, "1", function(v) Do("scale " .. v) end, "Размер", "1 — обычный, 1.5 — в полтора раза больше (.scene scale).")
local eEmote = Field("Анимация", IX, -198, FL, 70, "468", function(v) Do("emote " .. v) end, "Анимация", "Номер эмоции: 468 — руки вверх, 0 — нет (.scene emote).")

local castTarget = "soul"
Label("Каст", IX, -230)
local eCast = Edit(52, IX + FL, -226, "", "Заклинание", "Номер заклинания. Найти — в «Армори».")
local bTarget
bTarget = Btn("на душу", 64, IX + FL + 60, -226, function()
    castTarget = (castTarget == "soul") and "self" or "soul"
    bTarget:SetText(castTarget == "soul" and "на душу" or "на себя")
end, "Цель каста", "На душу сцены или на себя.")
local eEvery = Edit(22, IX + FL + 126, -226, "0", "Повтор, с", "0 — один раз при показе сцены.")
Btn("ОК", 34, IX + IC - 34, -226, function()
    if Val(eCast) ~= "" then Do("cast " .. Val(eCast) .. " " .. castTarget .. " " .. Val(eEvery)) end
end, "Каст", "(.scene cast заклинание цель секунды)")
Btn("Убрать каст", 96, IX, -250, function() Do("cast 0") end, "Убрать каст", "(.scene cast 0)")
Btn("Всем руки вверх", IC - 100, IX + 100, -250, function() Do("emoteall 468") end, "Всем руки вверх", "Анимация 468 всем NPC сцены (.scene emoteall 468).")
Label("|cff999999Экипировка и ауры — в «Армори».|r", IX, -280, nil, IC)

-- Крестовина сдвига: стрелки относительно твоего взгляда
cur = Sub("move", 148)
Header("Сдвиг выбранного (от твоего взгляда)", IX, -254)
local eStep = Edit(30, IX + IC - 38, -276, "0.5", "Шаг, м", "На сколько метров за одно нажатие.")
Label("шаг, м", IX + IC - 84, -280)
local function Nudge(axis) return function() Do("nudge " .. axis .. " " .. Val(eStep)) end end
local PX, PY, PS = IX + 4, -276, 40
Btn("Пов", PS, PX, PY, function() Do("nudge rot 15") end, "Повернуть влево", "+15° (.scene nudge rot 15)")
Btn("^", PS, PX + PS + 2, PY, Nudge("f"), "Вперёд", "(.scene nudge f шаг)")
Btn("Пов", PS, PX + (PS + 2) * 2, PY, function() Do("nudge rot -15") end, "Повернуть вправо", "−15° (.scene nudge rot -15)")
Btn("<", PS, PX, PY - 24, Nudge("l"), "Влево", "(.scene nudge l шаг)")
Btn("o", PS, PX + PS + 2, PY - 24, function() Do("face") end, "Лицом ко мне", "(.scene face)")
Btn(">", PS, PX + (PS + 2) * 2, PY - 24, Nudge("r"), "Вправо", "(.scene nudge r шаг)")
Btn("v", PS, PX + PS + 2, PY - 48, Nudge("b"), "Назад", "(.scene nudge b шаг)")
Btn("Выше", 60, PX + (PS + 2) * 3 + 8, PY - 24, Nudge("u"), "Выше", "(.scene nudge u шаг)")
Btn("Ниже", 60, PX + (PS + 2) * 3 + 8, PY - 48, Nudge("d"), "Ниже", "(.scene nudge d шаг)")

-- Поведение: что делает, путь, бой
cur = Sub("act", -28)
local ACTS = { { "stand", "Стоит" }, { "wander", "Бродит рядом" }, { "patrol", "Патруль по точкам" },
    { "walk", "Идёт по точкам 1 раз" }, { "follow", "Идёт за мной" }, { "attack", "Нападает на NPC" } }
local ACT_TITLE = {}
for _, a in ipairs(ACTS) do ACT_TITLE[a[1]] = a[2] end
local actSel = { act = "stand" }
local eActArg
-- Поведение — ряд квадратных кнопок-иконок (как панель действий)
local actBtns = {}
local ACT_ICON2 = { stand = "Ability_Warrior_DefensiveStance", wander = "Ability_Tracking", patrol = "Ability_Rogue_Sprint",
    walk = "Spell_Nature_Swiftness", follow = "Ability_Hunter_BeastCall", attack = "Ability_Warrior_Charge" }
local function PickAct(a)
    if a == "attack" then
        local t = Val(eActArg)
        if t == "" or tonumber(t) then Send(".scene act attack") else Do("act attack " .. t) end
    elseif a == "wander" then Do("act wander " .. (tonumber(Val(eActArg)) or 8))
    else Do("act " .. a) end
end
for i, a in ipairs(ACTS) do
    local b = CreateFrame("CheckButton", nil, cur, "ActionButtonTemplate")
    b:SetWidth(32); b:SetHeight(32)
    b:SetPoint("TOPLEFT", cur, "TOPLEFT", IX + 2 + (i - 1) * 40, -76)
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetAllPoints(b)
    ic:SetTexture("Interface\\Icons\\" .. ACT_ICON2[a[1]])
    b:SetScript("OnClick", function(self) self:SetChecked(actSel.act == a[1]); PickAct(a[1]) end)
    Tip(b, a[2], ({ stand = "Стоит на месте (.scene act stand).", wander = "Бродит в радиусе — радиус в поле ниже (.scene act wander r).",
        patrol = "Ходит по точкам пути по кругу (.scene act patrol).", walk = "Идёт по точкам один раз и встаёт (.scene act walk).",
        follow = "Идёт за тобой (игроком сцены) (.scene act follow).", attack = "Нападает на NPC сцены — метка цели в поле ниже (.scene act attack метка)." })[a[1]])
    b.act = a[1]
    actBtns[#actBtns + 1] = b
end
local function SyncActs() for _, b in ipairs(actBtns) do b:SetChecked(b.act == actSel.act) end end
local actName = Label("", IX, -114, "GameFontHighlight", IC)
local actArgLabel = Label("Радиус / метка цели", IX, -136)
eActArg = Edit(70, IX + 118, -132, "", "Радиус или цель",
    "Для «Бродит рядом» — радиус в метрах. Для «Нападает» — метка NPC сцены, на которого нападать.")
Btn("ОК", 34, IX + IC - 34, -132, function()
    local v = Val(eActArg)
    if actSel.act == "wander" then Do("act wander " .. (tonumber(v) or 8))
    elseif actSel.act == "attack" and v ~= "" then Do("act attack " .. v) end
end, "Применить", "Радиус блуждания или цель атаки.")

Header("Путь (патруль)", IX, -162)
local pathText = Label("Точек нет", IX, -182, nil, IC)
local w4 = math.floor((IC - 6) / 3)
Btn("+ Точка здесь", w4, IX, -198, function() Do("wp add") end, "Точка пути здесь",
    "Встань, куда NPC должен идти, и нажми. Первая точка включает патруль (.scene wp add).")
Btn("− Последняя", w4, IX + w4 + 3, -198, function() Do("wp undo") end, "Убрать последнюю точку", "(.scene wp undo)")
ConfirmBtn("Очистить", w4, IX + (w4 + 3) * 2, -198, function() Do("wp clear") end, "Очистить путь", "NPC снова стоит (.scene wp clear).")
local bRun
bRun = Btn("Шагом", w4, IX, -222, function() Do("run " .. (actSel.run and "off" or "on")) end,
    "Шагом / бегом", "Как NPC двигается (.scene run on|off).")
Btn("Точки в чат", w4 * 2 + 3, IX + w4 + 3, -222, function() Scene("wp list") end, "Точки пути в чат", "Координаты точек и расстояние до них (.scene wp list).")

Header("Бой", IX, -250)
local w2 = math.floor((IC - 4) / 2)
Btn("Враг игроков", w2, IX, -270, function() Do("hostile") end, "Враг игроков",
    "Сторона 14 и нападает сам: бьёт игроков рядом. Проверяй с .gm off (.scene hostile).")
Btn("Мирный", w2, IX + w2 + 4, -270, function() Do("friendly") end, "Мирный", "Сторона 35, не нападает (.scene friendly).")
local REACTS = { { "passive", "Не отвечает" }, { "defensive", "Отвечает на удар" }, { "aggressive", "Нападает сам" } }
Label("Реакция", IX, -326)
local ddReact = Drop(IX + FL, -322, 120, function()
    for _, r in ipairs(REACTS) do
        DropItem(r[2], actSel.react == r[1], function() Do("react " .. r[1]) end)
    end
end)
Label("Сторона", IX, -300)
local FACTIONS = { { 29, "Орда (29)" }, { 11, "Альянс (11)" }, { 14, "Враг всем (14)" }, { 35, "Мирный (35)" } }
local ddFaction = Drop(IX + FL, -296, 120, function()
    for _, fa in ipairs(FACTIONS) do
        DropItem(fa[2], tostring(fa[1]) == tostring(actSel.faction), function() Do("faction " .. fa[1]) end)
    end
end)
local eFaction = { SetText = function(_, v)
    local t = "сторона " .. tostring(v)
    for _, fa in ipairs(FACTIONS) do if tostring(fa[1]) == tostring(v) then t = fa[2] end end
    UIDropDownMenu_SetText(ddFaction, t)
end }
Label("|cff999999Бой в сцене: орку — сторона «Орда», человеку — «Альянс» и «Нападает» с меткой орка.|r", IX, -352, nil, IC)

Refresh = function()
    if not state.id then
        summary:SetText("Сцена не открыта: «Открыть» или «Новая»")
    else
        summary:SetText(string.format("«%s», карта %s: NPC %d, объектов %d", state.id, state.map, state.npcs, state.objs))
        eScene:SetText(state.id)
    end
    elemList:Set(state.rows)
    local selected
    for idx, r in ipairs(state.rows) do
        if r.kind == state.selKind and r.i == state.selI then selected = r; elemList:Show(idx) end
    end
    ShowModel(selected)
    if selected then
        selText:SetText(Describe(selected, true))
        if selected.kind == "npc" then
            eModel:SetText(selected.display)
            eScale:SetText(selected.scale)
            eEmote:SetText(selected.emote)
            eName:SetText(selected.name)
            eSelTag:SetText(selected.tag)
            actSel.act, actSel.run, actSel.react, actSel.faction = selected.act, selected.run, selected.react, selected.faction
            SyncActs()
            actName:SetText(ACT_TITLE[selected.act] or selected.act)
            for _, r in ipairs(REACTS) do if r[1] == selected.react then UIDropDownMenu_SetText(ddReact, r[2]) end end
            bRun:SetText(selected.run and "Бегом" or "Шагом")
            eFaction:SetText(selected.faction)
            if selected.act == "attack" then eActArg:SetText(selected.target)
            elseif selected.act == "wander" then eActArg:SetText(selected.radius) end
            pathText:SetText(selected.path > 0 and ("Точек пути: " .. selected.path ..
                ((selected.act == "patrol" or selected.act == "walk") and "" or "  |cffff6060(включи «Патруль»)|r")) or "Точек нет")
            if selected.cast ~= "0" then
                eCast:SetText(selected.cast)
                eEvery:SetText(selected.castEvery)
                castTarget = selected.castTarget
                bTarget:SetText(castTarget == "soul" and "на душу" or "на себя")
            end
        end
    else
        selText:SetText("ничего не выбрано: клик по строке слева или «Ближайший»")
    end
    UpdateContext()
end
RefreshFiles = function()
    UIDropDownMenu_SetText(ddFiles, "")
    UIDropDownMenu_SetText(ddMore, "Ещё…")
end
OnTab.scene = function() Scene("ls"); Scene("dump") end

------------------------------------------------------------------------
-- Раздел «Телепорт»
------------------------------------------------------------------------
cur = pages.tele
local RefreshTele
local eFind = Edit(170, 0, 0, "", "Поиск", "Часть имени точки телепорта, латиницей. Enter — искать.")
local function Find() Scene("telelist " .. Val(eFind)) end
eFind:SetScript("OnEnterPressed", function(self) self:ClearFocus(); Find() end)
Btn("Найти", 64, 184, 0, Find, "Найти", "(.scene telelist текст)")
Btn("Все", 46, 250, 0, function() eFind:SetText(""); Find() end, "Все точки", "")
local function Go(name) return function() Send(".tele " .. name) end end
local QUICK = { { "Шаттрат", "Shattrath" }, { "Чёрные топи", "TheBlackMorass" }, { "Ремул", "ShrineOfRemulos" },
    { "Лунная поляна", "Moonglade" }, { "Кузня Душ", "TheForgeOfSoulsInstance" }, { "GM-остров", "GMIsland" } }
for i, q in ipairs(QUICK) do
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
    Btn(q[1], 112, CW - 340 + col * 114 + 2, -26 - row * 24, Go(q[2]), q[1], "(.tele " .. q[2] .. ")")
end
local teleList = List(0, -78, CW, 14, function(r) Send(".tele " .. r.name) end, function(r)
    return r.name .. "   |cff999999" .. r.mapName .. "|r", false
end)
local teleSummary = Label("Клик по строке — перенестись", 0, -28, nil, CW - 350)

Header("Свои точки", 0, -362, COL)
local eNewTele = Edit(COL - 8, 0, -382, "", "Имя точки", "Латиницей, без пробелов.")
Btn("Сохранить место", 120, 0, -406, function()
    local name = Val(eNewTele):gsub("%s", "_")
    if name == "" then return end
    Send(".tele add " .. name)
    eFind:SetText(name)
    Later(1.5, Find)
end, "Сохранить это место", "Новая точка телепорта на твоём месте (.tele add имя).")
ConfirmBtn("Удалить", COL - 124, 124, -406, function()
    local name = Val(eNewTele)
    if name == "" then return end
    Send(".tele del " .. name)
    Later(1.5, Find)
end, "Удалить точку", "Удалить точку телепорта с этим именем (.tele del имя).")

Header("Мои координаты", RX, -362, COL)
local ePos = Edit(COL - 8, RX, -382, "", "Координаты", "Выделены — нажми Ctrl+C, чтобы скопировать.")
ePos:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
local posFormat, lastPos = "plain", nil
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
Btn("Получить", 90, RX, -406, function() Scene("where") end, "Мои координаты", "(.scene where)")
local bFmt
bFmt = Btn("Формат: текст", COL - 96, RX + 96, -406, function()
    posFormat = (posFormat == "plain") and "lua" or "plain"
    bFmt:SetText(posFormat == "plain" and "Формат: текст" or "Формат: Lua")
    ShowPos()
end, "Формат", "Текстом (как в чат) или таблицей Lua (для кода).")

RefreshTele = function()
    teleSummary:SetText(#teles == 0 and "Ничего не найдено" or
        string.format("Найдено: %d%s. Клик — перенестись", #teles, #teles >= 300 and "+ (уточни поиск)" or ""))
    teleList.offset = 0
    teleList:Set(teles)
end
OnTab.tele = function() if #teles == 0 then Scene("telelist") end end

------------------------------------------------------------------------
-- Раздел «Сервис»
------------------------------------------------------------------------
cur = pages.tools
Header("Прогресс персонажа (выбранного игрока или твой)", 0, 0, CW)
ConfirmBtn("Пройти главы заново", 200, 0, -22, function() Send(".progress chapters"); Later(3, ChapterDump) end,
    "Пройти главы заново", "Сбросить главы, пролог останется пройденным (.progress chapters).")
ConfirmBtn("Сбросить всё (с пролога)", 200, 206, -22, function() Send(".progress all"); Later(3, ChapterDump) end,
    "Сбросить всё", "Весь прогресс Хроник с самого пролога (.progress all).")

Header("Пролог", 0, -62, CW)
Btn("Пролог за Орду", 200, 0, -84, function() Send(".prologue horde") end, "Пролог за Орду", "Сцена prologue_horde, затем Шаттрат (.prologue horde).")
Btn("Пролог за Альянс", 200, 206, -84, function() Send(".prologue alliance") end, "Пролог за Альянс", "Сцена prologue_alliance, затем Шаттрат (.prologue alliance).")

Header("Сервер", 0, -124, CW)
Btn("Проверить сервер", 200, 0, -146, function() Send(".chron") end,
    "Проверить сервер", "Какая версия кода загружена и работают ли главы (.chron).")
Btn("Перечитать сюжеты", 200, 206, -146, function() Send(".story reload"); Later(1.5, ChapterDump) end,
    "Перечитать сюжеты", "Заново прочитать файлы .story без reload ale (.story reload).")
Label("Если сервер не отвечает или команды «не существует»: на сервере |cffffffffcd ~/wot && git pull|r, " ..
    "в консоли worldserver |cffffffffreload ale|r. Аддон обновляется отдельно: скачай его в веб-панели " ..
    "(«Аддон») и замени папку Interface\\AddOns\\ChroniclesEditor.", 0, -182, nil, CW)

Header("Окно", 0, -240, CW)
Btn("Сбросить положение", 200, 0, -262, function()
    f:ClearAllPoints(); f:SetPoint("CENTER", UIParent, "CENTER", 0, 0); SetScale(1)
    if DB then DB.pos = nil end
end, "Сбросить окно", "В центр экрана, обычный размер.")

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
        routeHead:SetText("Все места по порядку сюжета. Клик — выбрать, второй клик — перенестись.")
        route.items, route.pending = route.pending, {}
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
                if r.kind == "npc" and r.low == low and not (state.selKind == "npc" and state.selI == r.i) then
                    Do("pick npc " .. r.i)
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
