--[[
  Хроники Азерота — конструктор заданий из игры: .qe … (только GM). Окно — мастер в аддоне (/quest).
  Задания пишутся прямо в базу (quest_template и соседние таблицы), номера из своего диапазона.
  Ядро читает задания при старте, поэтому после правок — .qe apply (перечитать задания, ~1 с).

    .qe new <Название>        новое задание (выбрано); уровень — твой, для всех сторон
    .qe edit <id> / .qe list  выбрать задание / список своих заданий
    .qe show                  всё о выбранном служебными строками [SCN]q… (для аддона)
    .qe title <текст>         название
    .qe desc <текст>          описание: что говорит NPC, выдавая задание
    .qe goal <текст>          цель одной строкой (в журнале: «Задача»)
    .qe progress <текст>      что говорит NPC, если пришёл с невыполненным
    .qe done <текст>          что говорит NPC при сдаче
    .qe level <ур> [мин]      уровень задания и с какого уровня его видно
    .qe side horde|alliance|all
    .qe giver / .qe ender     выдаёт / принимает: твоя цель (NPC) или выбранный NPC сцены
    .qe kill <n> [entry]      цель «убить n»: entry или твоя цель / выбранный NPC сцены (до 4 целей)
    .qe collect <item> <n>    цель «принести n предметов» (до 4)
    .qe clearobj              убрать все цели (останется «поговорить» — сдать у принимающего)
    .qe xp 0..8               опыт: 0 нет, 1–2 мало, 3–5 обычно, 6–8 много (как у Blizzard)
    .qe money <медь>          деньги (10000 = 1 золотой)
    .qe item <item> [n]       предмет в награду (до 4); .qe choice <item> [n] — на выбор (до 6)
    .qe clearreward           убрать награды
    .qe after <id>            задание видно только после сдачи задания <id> (цепочка); 0 — без условия
    .qe apply                 перечитать задания и связи с NPC (изменения станут видны)
    .qe test                  взять выбранное себе (старое состояние сбрасывается)
    .qe del                   удалить задание

  Тексты клиент запоминает (кэш WDB): после правки текста уже виденного задания закрой игру и удали
  папку Cache\WDB — или посмотри на другом персонаже. Номера и цели меняются без этого.
]]
Chronicles = Chronicles or {}
local Q = {}
Chronicles.QuestEditor = Q

-- Настройки
local ID_FIRST, ID_LAST = 9100400, 9100999       -- задания конструктора
local RACES = { horde = 690, alliance = 1101, all = 0 }
local NPCFLAG_QUESTGIVER = 2
local EV_COMMAND = 42

local sel = {} -- [guidLow GM] = id выбранного задания

local function Msg(p, text) p:SendBroadcastMessage("|cff88ccff[Задание]|r " .. text) end
local function Out(p, line) p:SendBroadcastMessage("[SCN]" .. line) end
local function S(v) return "'" .. tostring(v or ""):gsub("\\", "\\\\"):gsub("'", "''") .. "'" end
local function Clean(v) return (tostring(v or ""):gsub("[~|]", "/")) end
-- Запись сразу (синхронно): WorldDBExecute асинхронный, и следующая команда мастера могла бы не увидеть правку
local function Exec(sql) WorldDBQuery(sql) end

local function Exists(id)
    local q = WorldDBQuery("SELECT 1 FROM quest_template WHERE ID = " .. id)
    return q ~= nil
end

-- Кого имел в виду GM: цель в мире или выбранный NPC сцены
local function TargetEntry(p)
    local u = p:GetSelection()
    local c = u and u:ToCreature()
    if c then return c:GetEntry(), c:GetName() end
    local ed = Chronicles.SceneEdit
    local st = ed and ed.edit[p:GetGUIDLow()]
    local e = st and st.sel and st.sel.kind == "npc" and st.data.npcs[st.sel.i]
    if e then return e.entry, e.name or ("NPC " .. e.entry) end
    return nil
end

-- Выдающим и принимающим нужен флаг «задания»: в шаблоне (для NPC в мире) и у NPC сцен (scenes.lua)
local givers = {} -- [entry] = true
local function LoadGivers()
    givers = {}
    for _, t in ipairs({ "creature_queststarter", "creature_questender" }) do
        local q = WorldDBQuery("SELECT DISTINCT id FROM " .. t .. " WHERE quest BETWEEN " .. ID_FIRST .. " AND " .. ID_LAST)
        if q then repeat givers[q:GetUInt32(0)] = true until not q:NextRow() end
    end
end
function Q.IsGiver(entry) return givers[entry] == true end

local function MarkGiver(entry)
    givers[entry] = true
    Exec("UPDATE creature_template SET npcflag = npcflag | " .. NPCFLAG_QUESTGIVER .. " WHERE entry = " .. entry)
end

local function Selected(p)
    local id = sel[p:GetGUIDLow()]
    if not id then Msg(p, "Сначала .qe new <Название> или .qe edit <id> (список: .qe list)") return nil end
    return id
end

local function Set(p, id, col, val, label)
    Exec("UPDATE quest_template SET " .. col .. " = " .. val .. " WHERE ID = " .. id)
    if label then Msg(p, label) end
end

-- Свободный слот в колонках N1..Nmax: первая, где 0
local function FreeSlot(id, prefix, max)
    local cols = {}
    for k = 1, max do cols[k] = prefix .. k end
    local q = WorldDBQuery("SELECT " .. table.concat(cols, ", ") .. " FROM quest_template WHERE ID = " .. id)
    if not q then return nil end
    for k = 1, max do if q:GetUInt32(k - 1) == 0 then return k end end
    return nil
end

local Cmd = {}

function Cmd.new(p, args)
    local title = table.concat(args, " ")
    if title == "" then Msg(p, "Пример: .qe new Тени над топью") return end
    local q = WorldDBQuery("SELECT IFNULL(MAX(ID), 0) FROM quest_template WHERE ID BETWEEN " .. ID_FIRST .. " AND " .. ID_LAST)
    local id = math.max(ID_FIRST, (q and q:GetUInt32(0) or 0) + 1, (Q.lastId or 0) + 1)
    if id > ID_LAST then Msg(p, "Номера заданий кончились (" .. ID_FIRST .. "–" .. ID_LAST .. ").") return end
    Q.lastId = id
    local lvl = p:GetLevel()
    Exec("INSERT INTO quest_template (ID, QuestType, QuestLevel, MinLevel, RewardXPDifficulty, AllowableRaces, LogTitle, LogDescription, QuestDescription, AreaDescription, QuestCompletionLog, ObjectiveText1, ObjectiveText2, ObjectiveText3, ObjectiveText4) VALUES (" ..
        id .. ", 2, " .. lvl .. ", 1, 4, 0, " .. S(title) .. ", '', '', '', '', '', '', '', '')")
    Exec("REPLACE INTO quest_offer_reward (ID, Emote1, RewardText) VALUES (" .. id .. ", 1, '')")
    Exec("REPLACE INTO quest_request_items (ID, EmoteOnComplete, EmoteOnIncomplete, CompletionText) VALUES (" .. id .. ", 1, 1, '')")
    sel[p:GetGUIDLow()] = id
    Msg(p, "Новое задание " .. id .. " «" .. title .. "». Дальше: .qe giver, .qe desc …, .qe kill …, .qe ender, .qe apply.")
    Out(p, "qsel~" .. id)
end

function Cmd.edit(p, args)
    local id = tonumber(args[1])
    if not id or not Exists(id) then Msg(p, "Нет задания " .. tostring(args[1]) .. ". Список: .qe list") return end
    sel[p:GetGUIDLow()] = id
    Msg(p, "Выбрано задание " .. id)
    Out(p, "qsel~" .. id)
end

function Cmd.list(p)
    local q = WorldDBQuery("SELECT t.ID, t.LogTitle, t.QuestLevel, " ..
        "(SELECT MIN(s.id) FROM creature_queststarter s WHERE s.quest = t.ID), " ..
        "(SELECT MIN(e.id) FROM creature_questender e WHERE e.quest = t.ID) " ..
        "FROM quest_template t WHERE t.ID BETWEEN " .. ID_FIRST .. " AND " .. ID_LAST .. " ORDER BY t.ID")
    local n = 0
    if q then
        repeat
            n = n + 1
            Out(p, table.concat({ "ql", q:GetUInt32(0), Clean(q:GetString(1)), q:GetUInt32(2), q:GetUInt32(3), q:GetUInt32(4) }, "~"))
        until not q:NextRow()
    end
    Out(p, "qlend~" .. n)
    if n == 0 then Msg(p, "Своих заданий пока нет: .qe new <Название>") end
end

local function NameOf(entry)
    if not entry or entry == 0 then return "" end
    local q = WorldDBQuery("SELECT name FROM creature_template WHERE entry = " .. entry)
    return q and Clean(q:GetString(0)) or ("NPC " .. entry)
end

function Cmd.show(p)
    local id = Selected(p); if not id then return end
    local q = WorldDBQuery("SELECT LogTitle, QuestDescription, LogDescription, QuestLevel, MinLevel, AllowableRaces, " ..
        "RewardXPDifficulty, RewardMoney, " ..
        "RequiredNpcOrGo1, RequiredNpcOrGo2, RequiredNpcOrGo3, RequiredNpcOrGo4, " ..
        "RequiredNpcOrGoCount1, RequiredNpcOrGoCount2, RequiredNpcOrGoCount3, RequiredNpcOrGoCount4, " ..
        "RequiredItemId1, RequiredItemId2, RequiredItemId3, RequiredItemId4, " ..
        "RequiredItemCount1, RequiredItemCount2, RequiredItemCount3, RequiredItemCount4, " ..
        "RewardItem1, RewardItem2, RewardItem3, RewardItem4, RewardAmount1, RewardAmount2, RewardAmount3, RewardAmount4, " ..
        "RewardChoiceItemID1, RewardChoiceItemID2, RewardChoiceItemID3, RewardChoiceItemID4, RewardChoiceItemID5, RewardChoiceItemID6 " ..
        "FROM quest_template WHERE ID = " .. id)
    if not q then Msg(p, "Задание " .. id .. " не найдено.") return end
    local u = function(i) return q:GetUInt32(i) end
    local side = ({ [690] = "horde", [1101] = "alliance" })[u(5)] or "all"
    local function one(sql) local r = WorldDBQuery(sql); return r and r:GetString(0) or "" end
    local function oneN(sql) local r = WorldDBQuery(sql); return r and r:GetUInt32(0) or 0 end
    local giver = oneN("SELECT MIN(id) FROM creature_queststarter WHERE quest = " .. id)
    local ender = oneN("SELECT MIN(id) FROM creature_questender WHERE quest = " .. id)
    local after = oneN("SELECT PrevQuestID FROM quest_template_addon WHERE ID = " .. id)
    -- общие поля
    Out(p, table.concat({ "qh", id, Clean(q:GetString(0)), u(3), u(4), side, u(6), u(7), giver, NameOf(giver), ender, NameOf(ender), after }, "~"))
    -- тексты отдельными строками: длинные
    Out(p, "qt~desc~" .. Clean(q:GetString(1)))
    Out(p, "qt~goal~" .. Clean(q:GetString(2)))
    Out(p, "qt~progress~" .. Clean(one("SELECT CompletionText FROM quest_request_items WHERE ID = " .. id)))
    Out(p, "qt~done~" .. Clean(one("SELECT RewardText FROM quest_offer_reward WHERE ID = " .. id)))
    for k = 0, 3 do
        if u(8 + k) ~= 0 then Out(p, table.concat({ "qo", "kill", u(8 + k), u(12 + k), NameOf(u(8 + k)) }, "~")) end
        if u(16 + k) ~= 0 then Out(p, table.concat({ "qo", "collect", u(16 + k), u(20 + k), "" }, "~")) end
        if u(24 + k) ~= 0 then Out(p, table.concat({ "qr", "item", u(24 + k), u(28 + k) }, "~")) end
    end
    for k = 0, 5 do if u(32 + k) ~= 0 then Out(p, table.concat({ "qr", "choice", u(32 + k), 1 }, "~")) end end
    Out(p, "qend~" .. id)
end

-- Текст: «.qe desc <текст>» заменяет, «.qe desc+ <текст>» дописывает (сообщение чата — до 255 байт,
-- длинный текст мастер шлёт частями). $B в тексте — перенос строки.
local function Text(col, label, tbl)
    tbl = tbl or "quest_template"
    local function set(append)
        return function(p, args)
            local id = Selected(p); if not id then return end
            local text = table.concat(args, " ")
            local val = append and ("CONCAT(" .. col .. ", ' ', " .. S(text) .. ")") or S(text)
            Exec("UPDATE " .. tbl .. " SET " .. col .. " = " .. val .. " WHERE ID = " .. id)
            if not append then Msg(p, label .. " сохранено. Применить: .qe apply") end
        end
    end
    return set(false), set(true)
end
Cmd.title, Cmd["title+"]       = Text("LogTitle", "Название")
Cmd.desc, Cmd["desc+"]         = Text("QuestDescription", "Описание")
Cmd.goal, Cmd["goal+"]         = Text("LogDescription", "Цель")
Cmd.progress, Cmd["progress+"] = Text("CompletionText", "Текст «ещё не выполнено»", "quest_request_items")
Cmd.done, Cmd["done+"]         = Text("RewardText", "Текст при сдаче", "quest_offer_reward")

function Cmd.level(p, args)
    local id = Selected(p); if not id then return end
    local lvl, minLvl = tonumber(args[1]), tonumber(args[2])
    if not lvl then Msg(p, "Пример: .qe level 5 3") return end
    Set(p, id, "QuestLevel", lvl)
    Set(p, id, "MinLevel", minLvl or math.max(1, lvl - 3), "Уровень " .. lvl .. ", видно с " .. (minLvl or math.max(1, lvl - 3)))
end

function Cmd.side(p, args)
    local id = Selected(p); if not id then return end
    local r = RACES[(args[1] or ""):lower()]
    if not r then Msg(p, "Пример: .qe side horde (horde, alliance, all)") return end
    Set(p, id, "AllowableRaces", r, "Для кого: " .. args[1])
end

local function Relation(tbl, label)
    return function(p, args)
        local id = Selected(p); if not id then return end
        local entry, name = tonumber(args[1]), nil
        if not entry then entry, name = TargetEntry(p) end
        if not entry then Msg(p, "Возьми NPC в цель (или выбери NPC сцены) и повтори.") return end
        Exec("DELETE FROM " .. tbl .. " WHERE quest = " .. id)
        Exec("INSERT INTO " .. tbl .. " (id, quest) VALUES (" .. entry .. ", " .. id .. ")")
        MarkGiver(entry)
        Msg(p, label .. ": " .. (name or NameOf(entry)) .. " (" .. entry .. "). Применить: .qe apply")
    end
end
Cmd.giver = Relation("creature_queststarter", "Выдаёт")
Cmd.ender = Relation("creature_questender", "Принимает")

function Cmd.kill(p, args)
    local id = Selected(p); if not id then return end
    local n = tonumber(args[1]) or 1
    local entry, name = tonumber(args[2]), nil
    if not entry then entry, name = TargetEntry(p) end
    if not entry then Msg(p, "Пример: .qe kill 5 3030 — или возьми NPC в цель: .qe kill 5") return end
    local k = FreeSlot(id, "RequiredNpcOrGo", 4)
    if not k then Msg(p, "Уже 4 цели «убить»: .qe clearobj") return end
    Exec("UPDATE quest_template SET RequiredNpcOrGo" .. k .. " = " .. entry .. ", RequiredNpcOrGoCount" .. k .. " = " .. n .. " WHERE ID = " .. id)
    Msg(p, "Цель: убить " .. n .. " × " .. (name or NameOf(entry)) .. ". Применить: .qe apply")
end

function Cmd.collect(p, args)
    local id = Selected(p); if not id then return end
    local item, n = tonumber(args[1]), tonumber(args[2]) or 1
    if not item then Msg(p, "Пример: .qe collect 2589 10") return end
    local k = FreeSlot(id, "RequiredItemId", 4)
    if not k then Msg(p, "Уже 4 цели «принести»: .qe clearobj") return end
    Exec("UPDATE quest_template SET RequiredItemId" .. k .. " = " .. item .. ", RequiredItemCount" .. k .. " = " .. n .. " WHERE ID = " .. id)
    Msg(p, "Цель: принести " .. n .. " × предмет " .. item .. ". Применить: .qe apply")
end

function Cmd.clearobj(p)
    local id = Selected(p); if not id then return end
    local parts = {}
    for k = 1, 4 do
        parts[#parts + 1] = "RequiredNpcOrGo" .. k .. " = 0, RequiredNpcOrGoCount" .. k .. " = 0"
        parts[#parts + 1] = "RequiredItemId" .. k .. " = 0, RequiredItemCount" .. k .. " = 0"
    end
    Exec("UPDATE quest_template SET " .. table.concat(parts, ", ") .. " WHERE ID = " .. id)
    Msg(p, "Цели убраны: задание сдаётся простым разговором с принимающим.")
end

function Cmd.xp(p, args)
    local id = Selected(p); if not id then return end
    local v = tonumber(args[1])
    if not v or v < 0 or v > 8 then Msg(p, "Пример: .qe xp 4 (0 нет … 8 много)") return end
    Set(p, id, "RewardXPDifficulty", v, "Опыт: " .. v)
end

function Cmd.money(p, args)
    local id = Selected(p); if not id then return end
    local v = tonumber(args[1])
    if not v then Msg(p, "Пример: .qe money 2500 (25 серебра)") return end
    Set(p, id, "RewardMoney", v, string.format("Деньги: %d з %d с %d м", math.floor(v / 10000), math.floor(v / 100) % 100, v % 100))
end

function Cmd.item(p, args)
    local id = Selected(p); if not id then return end
    local item, n = tonumber(args[1]), tonumber(args[2]) or 1
    if not item then Msg(p, "Пример: .qe item 2589 5") return end
    local k = FreeSlot(id, "RewardItem", 4)
    if not k then Msg(p, "Уже 4 предмета в награде: .qe clearreward") return end
    Exec("UPDATE quest_template SET RewardItem" .. k .. " = " .. item .. ", RewardAmount" .. k .. " = " .. n .. " WHERE ID = " .. id)
    Msg(p, "Награда: " .. n .. " × предмет " .. item)
end

function Cmd.choice(p, args)
    local id = Selected(p); if not id then return end
    local item, n = tonumber(args[1]), tonumber(args[2]) or 1
    if not item then Msg(p, "Пример: .qe choice 2589") return end
    local k = FreeSlot(id, "RewardChoiceItemID", 6)
    if not k then Msg(p, "Уже 6 предметов на выбор: .qe clearreward") return end
    Exec("UPDATE quest_template SET RewardChoiceItemID" .. k .. " = " .. item .. ", RewardChoiceItemQuantity" .. k .. " = " .. n .. " WHERE ID = " .. id)
    Msg(p, "Награда на выбор: предмет " .. item)
end

function Cmd.clearreward(p)
    local id = Selected(p); if not id then return end
    local parts = { "RewardMoney = 0" }
    for k = 1, 4 do parts[#parts + 1] = "RewardItem" .. k .. " = 0, RewardAmount" .. k .. " = 0" end
    for k = 1, 6 do parts[#parts + 1] = "RewardChoiceItemID" .. k .. " = 0, RewardChoiceItemQuantity" .. k .. " = 0" end
    Exec("UPDATE quest_template SET " .. table.concat(parts, ", ") .. " WHERE ID = " .. id)
    Msg(p, "Награды (кроме опыта) убраны.")
end

function Cmd.after(p, args)
    local id = Selected(p); if not id then return end
    local prev = tonumber(args[1])
    if not prev then Msg(p, "Пример: .qe after 9100400 (0 — без условия)") return end
    Exec("INSERT INTO quest_template_addon (ID, PrevQuestID) VALUES (" .. id .. ", " .. prev .. ") ON DUPLICATE KEY UPDATE PrevQuestID = " .. prev)
    Msg(p, prev == 0 and "Без предыдущего задания." or ("Видно после сдачи задания " .. prev .. "."))
end

function Cmd.apply(p)
    RunCommand("reload quest_template") -- перечитывает и задания, и связи с NPC
    for entry in pairs(givers) do RunCommand("reload creature_template " .. entry) end
    -- NPC открытой сцены пересоздать, чтобы выдающие получили «!»
    local ed = Chronicles.SceneEdit
    local st = ed and ed.edit[p:GetGUIDLow()]
    p:RegisterEvent(function(_, _, _, pl)
        if not pl then return end
        if st and st.data.map == pl:GetMapId() then
            for i in ipairs(st.data.npcs) do ed.Respawn(pl, st, i) end
            ed.Dump(pl, st)
        end
        Msg(pl, "Задания перечитаны.")
    end, 1500, 1)
end

function Cmd.test(p)
    local id = Selected(p); if not id then return end
    p:RemoveQuest(id) -- из журнала и из сданных
    p:RegisterEvent(function(_, _, _, pl)
        if not pl then return end
        pl:AddQuest(id)
        Msg(pl, pl:HasQuest(id) and ("Задание " .. id .. " в журнале.") or "Не вышло: сначала .qe apply, проверь уровень и сторону.")
    end, 500, 1)
end

function Cmd.del(p)
    local id = Selected(p); if not id then return end
    for _, t in ipairs({ "quest_template", "quest_template_addon", "quest_offer_reward", "quest_request_items" }) do
        Exec("DELETE FROM " .. t .. " WHERE ID = " .. id)
    end
    Exec("DELETE FROM creature_queststarter WHERE quest = " .. id)
    Exec("DELETE FROM creature_questender WHERE quest = " .. id)
    sel[p:GetGUIDLow()] = nil
    Msg(p, "Задание " .. id .. " удалено. Применить: .qe apply")
end

function Cmd.help(p)
    Msg(p, ".qe new <Название> · edit <id> · list · title/desc/goal/progress/done <текст> · level · side · giver · ender · kill <n> · collect <item> <n> · xp · money · item · choice · after <id> · apply · test · del. Окно: /quest")
end

RegisterPlayerEvent(EV_COMMAND, function(_, p, command)
    if not p or not command then return end
    local words = {}
    for w in command:gsub("^%s*%.?", ""):gmatch("%S+") do words[#words + 1] = w end
    if not words[1] or words[1]:lower() ~= "qe" then return end
    if p:GetGMRank() < 1 then return end
    local sub = (words[2] or "help"):lower()
    local args = {}
    for i = 3, #words do args[#args + 1] = words[i] end
    local fn = Cmd[sub]
    if not fn then Msg(p, "Нет такой команды. .qe help") return false end
    local ok, err = pcall(fn, p, args)
    if not ok then
        print("[Chronicles] quest_editor: " .. tostring(err))
        p:SendBroadcastMessage("|cffff4040[Ошибка]|r .qe " .. sub .. ": " .. tostring(err))
    end
    return false
end)

LoadGivers()
print("[Chronicles] quest_editor.lua loaded")
