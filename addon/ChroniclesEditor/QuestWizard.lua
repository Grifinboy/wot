--[[
  Хроники Азерота — мастер заданий (WoW 3.3.5a, только для GM).
  Шаги: 1 Задание → 2 Кто выдаёт → 3 Тексты → 4 Цель → 5 Награда → 6 Кто принимает → 7 Проверка.
  Открыть: /quest или ChroniclesQuestWizard_Open([id]).
  Сервер: команды .qe … (lua/server/editor/quest_editor.lua), ответы — строки [SCN]q… (спрятаны из чата).
]]

local W, H = 520, 540
local AF = "Interface\\AchievementFrame\\"
local STEPS = { "Задание", "Выдаёт", "Тексты", "Цель", "Награда", "Принимает", "Проверка" }
local CHUNK = 180 -- байт текста в одной команде (сообщение чата — до 255 байт)

local Z = { step = 1, id = nil, list = {}, listPending = {}, q = nil, pending = nil }

local function Send(cmd) SendChatMessage(cmd, "SAY") end
local function QE(cmd) Send(".qe " .. cmd) end
local function Say(text) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100[Мастер заданий]|r " .. text) end

------------------------------------------------------------------------
-- Окно
------------------------------------------------------------------------
local f = CreateFrame("Frame", "ChroniclesQuestWizardFrame", UIParent)
f:SetWidth(W); f:SetHeight(H)
f:SetPoint("CENTER", UIParent, "CENTER", -260, 30)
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
tinsert(UISpecialFrames, "ChroniclesQuestWizardFrame")

local banner = f:CreateTexture(nil, "OVERLAY")
banner:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
banner:SetWidth(320); banner:SetHeight(64)
banner:SetPoint("TOP", f, "TOP", 0, 12)
local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", f, "TOP", 0, -1)
title:SetText("Мастер заданий")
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
local function Edit(parent, w, x, y)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetWidth(w); e:SetHeight(20)
    e:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    e:SetAutoFocus(false)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return e
end
-- Многострочное поле в рамке (как письмо в почте)
local PANEL = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local function Memo(parent, w, h, x, y)
    local box = CreateFrame("Frame", nil, parent)
    box:SetWidth(w); box:SetHeight(h)
    box:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    box:SetBackdrop(PANEL)
    box:SetBackdropColor(0, 0, 0, 0.8)
    box:SetBackdropBorderColor(0.6, 0.5, 0.3)
    local e = CreateFrame("EditBox", nil, box)
    e:SetMultiLine(true)
    e:SetAutoFocus(false)
    e:SetFontObject(GameFontHighlightSmall)
    e:SetWidth(w - 14)
    e:SetHeight(h - 10)
    e:SetPoint("TOPLEFT", box, "TOPLEFT", 7, -5)
    e:SetMaxLetters(1000)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() e:SetFocus() end)
    return e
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

local stepText = Label(f, "", 26, -30, "GameFontHighlightSmall", W - 52)
stepText:SetJustifyH("CENTER")
local hint = Label(f, "", 26, -48, "GameFontDisableSmall", W - 52)
hint:SetJustifyH("CENTER")
hint:SetHeight(26)

local pages = {}
for i = 1, #STEPS do
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", f, "TOPLEFT", 26, -78)
    p:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -26, 56)
    p:Hide()
    pages[i] = p
end
local Show, Refresh

------------------------------------------------------------------------
-- Длинный текст частями: «.qe desc <часть 1>», «.qe desc+ <часть 2>» …; перенос строки — $B
------------------------------------------------------------------------
local function SendText(cmd, text)
    text = (text or ""):gsub("\r", ""):gsub("\n", " $B "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    local parts, cur = {}, ""
    for word in text:gmatch("%S+") do
        if #cur + #word + 1 > CHUNK and cur ~= "" then parts[#parts + 1] = cur; cur = word
        else cur = (cur == "" and word) or (cur .. " " .. word) end
    end
    if cur ~= "" or #parts == 0 then parts[#parts + 1] = cur end
    for i, part in ipairs(parts) do QE(cmd .. (i > 1 and "+" or "") .. " " .. part) end
end
local function FromServer(text) return ((text or ""):gsub(" ?%$B ?", "\n")) end

------------------------------------------------------------------------
-- 1. Задание: новое или из списка
------------------------------------------------------------------------
local eTitle, sideBtns, lvlSlider, listRows = nil, {}, nil, {}
do
    local p = pages[1]
    Label(p, "Новое задание", 0, 0)
    Label(p, "Название", 0, -26, "GameFontHighlightSmall")
    eTitle = Edit(p, 300, 80, -22)
    Btn(p, "Создать", 80, 388, -21, function()
        local t = (eTitle:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if t == "" then Say("Впиши название.") return end
        Z.pending = "new"
        QE("new " .. t)
    end)
    Label(p, "Мои задания", 0, -60)
    for i = 1, 9 do
        local b = CreateFrame("Button", nil, p)
        b:SetWidth(W - 60); b:SetHeight(22)
        b:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -78 - (i - 1) * 24)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        local ic = b:CreateTexture(nil, "ARTWORK")
        ic:SetWidth(18); ic:SetHeight(18)
        ic:SetPoint("LEFT", b, "LEFT", 2, 0)
        ic:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon")
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", ic, "RIGHT", 6, 0)
        b.text:SetWidth(W - 90); b.text:SetJustifyH("LEFT")
        b:SetScript("OnClick", function(self) if self.q then Z.pending = "edit"; QE("edit " .. self.q.id) end end)
        listRows[i] = b
    end
    Btn(p, "Обновить список", 140, 0, -300, function() QE("list") end)
end

------------------------------------------------------------------------
-- 2 и 6. Кто выдаёт / принимает
------------------------------------------------------------------------
local giverText, enderText
local function WhoPage(p, cmd, what)
    Label(p, what, 0, 0)
    local cur = Label(p, "", 0, -24, "GameFontHighlight", W - 60)
    Label(p, "Возьми нужного NPC в цель (или выбери NPC в билдере) и нажми кнопку.", 0, -56, "GameFontHighlightSmall", W - 60)
    local b = Btn(p, "Это он: моя цель", 200, 0, -84, function() QE(cmd); QE("show") end, 30)
    Tip(b, "Моя цель", "Берётся NPC в цели; если цели нет — NPC, выбранный в билдере (/sb → «Сцена»).")
    return cur
end
do
    giverText = WhoPage(pages[2], "giver", "Кто выдаёт задание")
    enderText = WhoPage(pages[6], "ender", "Кто принимает задание")
    local same = Btn(pages[6], "Тот же, кто выдаёт", 200, 220, -84, function()
        if Z.q and Z.q.giver > 0 then QE("ender " .. Z.q.giver); QE("show") else Say("Сначала выбери, кто выдаёт.") end
    end, 30)
    Tip(same, "Тот же NPC", "Сдать задание тому же, кто его дал.")
    Label(pages[2], "Уровень задания", 0, -140)
    lvlSlider = CreateFrame("Slider", "ChroniclesQuestLevel", pages[2], "OptionsSliderTemplate")
    lvlSlider:SetWidth(260)
    lvlSlider:SetPoint("TOPLEFT", pages[2], "TOPLEFT", 140, -142)
    lvlSlider:SetMinMaxValues(1, 80)
    lvlSlider:SetValueStep(1)
    _G["ChroniclesQuestLevelLow"]:SetText("1")
    _G["ChroniclesQuestLevelHigh"]:SetText("80")
    lvlSlider:SetScript("OnValueChanged", function(self, v)
        _G["ChroniclesQuestLevelText"]:SetText("Уровень " .. math.floor(v))
    end)
    lvlSlider:SetScript("OnMouseUp", function(self) QE("level " .. math.floor(self:GetValue())) end)
    Label(pages[2], "Для кого", 0, -186)
    for i, s in ipairs({ { "horde", "Орда" }, { "alliance", "Альянс" }, { "all", "Все" } }) do
        local b = Btn(pages[2], s[2], 100, 140 + (i - 1) * 104, -182, function() QE("side " .. s[1]); QE("show") end)
        b.side = s[1]
        sideBtns[i] = b
    end
end

------------------------------------------------------------------------
-- 3. Тексты
------------------------------------------------------------------------
local memos = {}
do
    local p = pages[3]
    local defs = {
        { key = "desc",     title = "Что говорит, выдавая задание", h = 96 },
        { key = "goal",     title = "Цель одной строкой (журнал)",  h = 34 },
        { key = "progress", title = "Если пришёл, не выполнив",      h = 44 },
        { key = "done",     title = "Что говорит при сдаче",        h = 64 },
    }
    local y = 0
    for _, d in ipairs(defs) do
        Label(p, d.title, 0, y, "GameFontNormalSmall")
        memos[d.key] = Memo(p, W - 56, d.h, 0, y - 14)
        y = y - d.h - 22
    end
    Label(p, "$N — имя игрока, $gон:она; — по полу. Пустая строка — новый абзац.", 0, y + 4, "GameFontDisableSmall", W - 56)
end
local function SaveTexts()
    if not Z.q then return end
    for key, e in pairs(memos) do
        local text = e:GetText() or ""
        if text ~= (Z.q.texts[key] or "") then
            SendText(key, text)
            Z.q.texts[key] = text
        end
    end
end

------------------------------------------------------------------------
-- 4. Цель
------------------------------------------------------------------------
local objText, countSlider
do
    local p = pages[4]
    Label(p, "Сейчас", 0, 0)
    objText = Label(p, "", 0, -20, "GameFontHighlight", W - 60)
    objText:SetHeight(70); objText:SetJustifyV("TOP")
    Label(p, "Сколько", 0, -104)
    countSlider = CreateFrame("Slider", "ChroniclesQuestCount", p, "OptionsSliderTemplate")
    countSlider:SetWidth(240)
    countSlider:SetPoint("TOPLEFT", p, "TOPLEFT", 100, -106)
    countSlider:SetMinMaxValues(1, 30)
    countSlider:SetValueStep(1)
    countSlider:SetValue(5)
    _G["ChroniclesQuestCountLow"]:SetText("1")
    _G["ChroniclesQuestCountHigh"]:SetText("30")
    _G["ChroniclesQuestCountText"]:SetText("5")
    countSlider:SetScript("OnValueChanged", function(_, v) _G["ChroniclesQuestCountText"]:SetText(math.floor(v)) end)
    local function N() return math.floor(countSlider:GetValue()) end
    local b1 = Btn(p, "Убить: моя цель", 200, 0, -146, function() QE("kill " .. N()); QE("show") end)
    Tip(b1, "Убить N", "Кого — NPC у тебя в цели (или выбранный в билдере).")
    local b2 = Btn(p, "Убить: найти в Армори", 200, 210, -146, function()
        if not ChroniclesArmory_Pick then Say("Нет окна Армори.") return end
        ChroniclesArmory_Pick("npc", function(id) QE("kill " .. N() .. " " .. id); QE("show") end, "Кого убить?")
    end)
    local b3 = Btn(p, "Принести: найти предмет", 200, 0, -174, function()
        if not ChroniclesArmory_Pick then Say("Нет окна Армори.") return end
        ChroniclesArmory_Pick("item", function(id) QE("collect " .. id .. " " .. N()); QE("show") end, "Что принести?")
    end)
    Tip(b3, "Принести N предметов", "Предмет должен где-то выпадать или выдаваться — иначе задание не выполнить.")
    Btn(p, "Убрать все цели", 200, 210, -174, function() QE("clearobj"); QE("show") end)
    Label(p, "Без целей задание выполняется разговором: игрок просто приходит к тому, кто принимает.", 0, -212, "GameFontDisableSmall", W - 60)
end

------------------------------------------------------------------------
-- 5. Награда
------------------------------------------------------------------------
local rewText, xpBtns, eGold, eSilver = nil, {}, nil, nil
do
    local p = pages[5]
    Label(p, "Опыт", 0, 0)
    for i, x in ipairs({ { 0, "Нет" }, { 2, "Мало" }, { 4, "Обычно" }, { 7, "Много" } }) do
        local b = Btn(p, x[2], 90, 80 + (i - 1) * 94, 4, function() QE("xp " .. x[1]); QE("show") end)
        b.xp = x[1]
        xpBtns[i] = b
    end
    Label(p, "Деньги", 0, -36)
    eGold = Edit(p, 50, 80, -32)
    Label(p, "з", 136, -36, "GameFontHighlightSmall")
    eSilver = Edit(p, 40, 156, -32)
    Label(p, "с", 202, -36, "GameFontHighlightSmall")
    Btn(p, "OK", 50, 222, -31, function()
        local v = (tonumber(eGold:GetText()) or 0) * 10000 + (tonumber(eSilver:GetText()) or 0) * 100
        QE("money " .. v); QE("show")
    end)
    Label(p, "Предметы", 0, -70)
    rewText = Label(p, "", 0, -90, "GameFontHighlightSmall", W - 60)
    rewText:SetHeight(90); rewText:SetJustifyV("TOP")
    Btn(p, "+ Предмет", 140, 0, -190, function()
        if not ChroniclesArmory_Pick then Say("Нет окна Армори.") return end
        ChroniclesArmory_Pick("item", function(id) QE("item " .. id .. " 1"); QE("show") end, "Предмет в награду")
    end)
    local ch = Btn(p, "+ На выбор", 140, 150, -190, function()
        if not ChroniclesArmory_Pick then Say("Нет окна Армори.") return end
        ChroniclesArmory_Pick("item", function(id) QE("choice " .. id); QE("show") end, "Награда на выбор")
    end)
    Tip(ch, "На выбор", "Игрок выбирает один из этих предметов при сдаче (до 6).")
    Btn(p, "Убрать награды", 140, 300, -190, function() QE("clearreward"); QE("show") end)
end

------------------------------------------------------------------------
-- 7. Проверка
------------------------------------------------------------------------
local summary
do
    local p = pages[7]
    summary = Label(p, "", 0, 0, "GameFontHighlightSmall", W - 60)
    summary:SetHeight(220); summary:SetJustifyV("TOP")
    local a = Btn(p, "Применить", 150, 0, -250, function() QE("apply") end, 30)
    Tip(a, "Применить", "Сервер перечитает задания (.qe apply). У выдающего NPC появится «!».")
    local t = Btn(p, "Взять себе", 150, 160, -250, function() QE("test") end, 30)
    Tip(t, "Взять себе", "Задание сразу в твой журнал (старый прогресс по нему сбрасывается).")
    local d = Btn(p, "Удалить задание", 150, 320, -250, function() StaticPopup_Show("CHRONICLES_QE_DELETE") end, 30)
    Tip(d, "Удалить", "Удалить задание из базы (.qe del).")
    StaticPopupDialogs["CHRONICLES_QE_DELETE"] = {
        text = "Удалить задание насовсем?", button1 = YES, button2 = NO,
        OnAccept = function() QE("del"); Z.id, Z.q = nil, nil; Show(1); QE("list") end,
        timeout = 0, whileDead = 1, hideOnEscape = 1,
    }
end

------------------------------------------------------------------------
-- Кнопки внизу, шаги
------------------------------------------------------------------------
local backBtn = Btn(f, "<< Назад", 110, 26, -(H - 46), function() if Z.step > 1 then Show(Z.step - 1) end end)
local nextBtn = Btn(f, "Далее >>", 130, W - 156, -(H - 46), function()
    if Z.step == 3 then SaveTexts(); QE("show") end
    if Z.step < #STEPS then Show(Z.step + 1) else f:Hide() end
end)

local HINTS = {
    "Создай новое задание или выбери своё из списка.",
    "Кто даёт задание, какого оно уровня и для какой стороны.",
    "Тексты NPC. Сохраняются, когда нажмёшь «Далее».",
    "Что сделать: убить, принести или просто прийти поговорить.",
    "Что игрок получит.",
    "Кому сдавать.",
    "Примени и возьми задание себе, чтобы проверить.",
}

local function ItemName(id) return (GetItemInfo(id)) or ("предмет " .. id) end

Refresh = function()
    local q = Z.q
    -- 1: список
    for i, b in ipairs(listRows) do
        local it = Z.list[i]
        b.q = it
        if it then
            b.text:SetText(string.format("%s  |cff808080ур. %d · %d|r%s", it.title, it.level, it.id,
                it.giver == 0 and "  |cffff6060нет выдающего|r" or ""))
            b:Show()
        else b:Hide() end
    end
    if not q then return end
    title:SetText(q.title ~= "" and q.title or "Мастер заданий")
    giverText:SetText(q.giver > 0 and ("|cff40ff40" .. q.giverName .. "|r  |cff808080(" .. q.giver .. ")|r") or "|cffff6060ещё не выбран|r")
    enderText:SetText(q.ender > 0 and ("|cff40ff40" .. q.enderName .. "|r  |cff808080(" .. q.ender .. ")|r") or "|cffff6060ещё не выбран|r")
    lvlSlider:SetValue(q.level)
    for _, b in ipairs(sideBtns) do if b.side == q.side then b:LockHighlight() else b:UnlockHighlight() end end
    for _, b in ipairs(xpBtns) do if b.xp == q.xp or (b.xp == 4 and q.xp >= 3 and q.xp <= 5) or (b.xp == 7 and q.xp >= 6) or (b.xp == 2 and (q.xp == 1 or q.xp == 2)) then b:LockHighlight() else b:UnlockHighlight() end end
    -- цели
    local lines = {}
    for _, o in ipairs(q.objs) do
        lines[#lines + 1] = o.kind == "kill" and ("• Убить " .. o.count .. " × " .. (o.name ~= "" and o.name or ("NPC " .. o.id)))
            or ("• Принести " .. o.count .. " × " .. ItemName(o.id))
    end
    objText:SetText(#lines > 0 and table.concat(lines, "\n") or "• Поговорить: прийти к тому, кто принимает")
    -- награды
    local rl = {}
    for _, r in ipairs(q.rewards) do
        rl[#rl + 1] = (r.kind == "choice" and "• на выбор: " or "• ") .. ItemName(r.id) .. (r.count > 1 and (" × " .. r.count) or "")
    end
    rewText:SetText(#rl > 0 and table.concat(rl, "\n") or "|cff808080нет|r")
    eGold:SetText(math.floor(q.money / 10000)); eSilver:SetText(math.floor(q.money / 100) % 100)
    -- итог
    local ok = function(b) return b and "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t " or "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14|t " end
    local sideName = ({ horde = "Орда", alliance = "Альянс" })[q.side] or "все"
    summary:SetText(table.concat({
        "|cffffd100" .. q.title .. "|r  (" .. q.id .. ", ур. " .. q.level .. ", " .. sideName .. ")",
        ok(q.giver > 0) .. "Выдаёт: " .. (q.giver > 0 and q.giverName or "не выбран"),
        ok((q.texts.desc or "") ~= "") .. "Текст задания",
        ok(true) .. "Цель: " .. (#lines > 0 and (#lines .. " шт.") or "поговорить"),
        ok(q.xp > 0 or q.money > 0 or #q.rewards > 0) .. "Награда",
        ok(q.ender > 0) .. "Принимает: " .. (q.ender > 0 and q.enderName or "не выбран"),
        "",
        "|cff808080Если правил тексты уже виденного задания, клиент может показывать старые: закрой игру и удали папку Cache\\WDB.|r",
    }, "\n"))
end

Show = function(step)
    if step > 1 and not Z.q then Say("Сначала создай или выбери задание.") step = 1 end
    Z.step = step
    for i, p in ipairs(pages) do if i == step then p:Show() else p:Hide() end end
    local parts = {}
    for i, s in ipairs(STEPS) do
        parts[i] = (i == step and "|cffffffff" or i < step and "|cffffd100" or "|cff808080") .. i .. ". " .. s .. "|r"
    end
    stepText:SetText(table.concat(parts, " · "))
    hint:SetText(HINTS[step])
    if step > 1 then backBtn:Enable() else backBtn:Disable() end
    nextBtn:SetText(step == #STEPS and "Закрыть" or "Далее >>")
    if step == 1 or not Z.q then nextBtn:Disable() else nextBtn:Enable() end
    if step == 3 and Z.q then
        for key, e in pairs(memos) do e:SetText(Z.q.texts[key] or "") end
    end
    Refresh()
end

------------------------------------------------------------------------
-- Ответы сервера [SCN]q…
------------------------------------------------------------------------
local building -- собираемое задание из строк qh/qt/qo/qr до qend
local function Split(s)
    local out = {}
    for part in (s .. "~"):gmatch("([^~]*)~") do out[#out + 1] = part end
    return out
end
local function OnQ(line)
    local p = Split(line)
    local k = p[1]
    if k == "ql" then
        table.insert(Z.listPending, { id = tonumber(p[2]), title = p[3], level = tonumber(p[4]) or 1,
            giver = tonumber(p[5]) or 0, ender = tonumber(p[6]) or 0 })
    elseif k == "qlend" then
        Z.list, Z.listPending = Z.listPending, {}
        Refresh()
    elseif k == "qsel" then
        Z.id = tonumber(p[2])
        QE("show")
    elseif k == "qh" then
        building = { id = tonumber(p[2]), title = p[3], level = tonumber(p[4]) or 1, minLevel = tonumber(p[5]) or 1,
            side = p[6], xp = tonumber(p[7]) or 0, money = tonumber(p[8]) or 0,
            giver = tonumber(p[9]) or 0, giverName = p[10] or "", ender = tonumber(p[11]) or 0, enderName = p[12] or "",
            after = tonumber(p[13]) or 0, texts = {}, objs = {}, rewards = {} }
    elseif k == "qt" and building then
        building.texts[p[2]] = FromServer(table.concat(p, "~", 3))
    elseif k == "qo" and building then
        table.insert(building.objs, { kind = p[2], id = tonumber(p[3]), count = tonumber(p[4]) or 1, name = p[5] or "" })
    elseif k == "qr" and building then
        table.insert(building.rewards, { kind = p[2], id = tonumber(p[3]), count = tonumber(p[4]) or 1 })
    elseif k == "qend" and building then
        local first = not Z.q or Z.q.id ~= building.id
        Z.q, building = building, nil
        if Z.step == 3 then -- не затирать то, что GM сейчас печатает
        elseif first and Z.pending then Z.pending = nil; Show(2); return end
        Refresh()
    end
end

ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
    if type(msg) ~= "string" or not msg:find("^%[SCN%]q[a-z]*~") then return false end
    if Z.lastMsg ~= msg or Z.lastAt ~= GetTime() then
        Z.lastMsg, Z.lastAt = msg, GetTime()
        OnQ(msg:sub(6))
    end
    return true
end)

------------------------------------------------------------------------
-- Открытие
------------------------------------------------------------------------
function ChroniclesQuestWizard_Open(id)
    f:Show()
    Z.q = nil
    Show(1)
    QE("list")
    if id then Z.pending = "edit"; QE("edit " .. id) end
end

SLASH_CHRONICLESQUEST1 = "/quest"
SlashCmdList["CHRONICLESQUEST"] = function(msg)
    if f:IsShown() and (msg or "") == "" then f:Hide() else ChroniclesQuestWizard_Open(tonumber(msg)) end
end
