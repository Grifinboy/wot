--[[
  Хроники Азерота — сброс прогресса персонажа (для теста: пройти главы заново).

  Своя команда .progress (не .reset: это штатная команда ядра). GM-команды (аккаунт GM, .gm on не нужен). Действуют на выбранного игрока, иначе на себя:
    .progress chapters  — главы заново: задания глав снимаются, Знание истории за главы
                       вычитается, уровень возвращается к 2 (как после пролога), глава в
                       Чёрных топях останавливается, инстанс отвязывается, перенос в Шаттрат.
                       Пролог и задания Шаттрата остаются: можно сразу идти в портал А'дала.
    .progress all       — всё с нуля: плюс задания Шаттрата, пролог, Знание истории, уровень 1;
                       сразу запускается пролог.
  В билдере (/sb) — кнопки во вкладке «Главы».
]]
Chronicles = Chronicles or {}

local C = {
    -- Задания Шаттрата: «Голос наару» (Орда/Альянс) и «Начало начал» (Альянс/Орда)
    HUB_QUESTS = { 9100100, 9100101, 9100102, 9100103 },
    LEVEL_AFTER_PROLOGUE = 2,  -- уровень после «.progress chapters»
    LEVEL_START          = 1,  -- уровень после «.progress all»
    KNOWLEDGE_PROLOGUE   = 0.5,-- Знание истории за пролог
    INSTANCE_DELAY       = 3000, -- мс: отвязать инстанс, когда игрок уже вышел из него
}

local EV_COMMAND = 42

local function Msg(gm, text) gm:SendBroadcastMessage("|cff88ff88[GM]|r " .. text) end

-- Убрать главу, в которой стоит игрок (если там больше никого нет)
local function StopRunOf(player)
    local Ch = Chronicles.Chapters
    local run = Ch and Ch.RunOf(player)
    if not run then return false end
    for _, p in ipairs(run:Players()) do
        if p:GetGUIDLow() ~= player:GetGUIDLow() then return false end
    end
    Ch.Stop(run, player)
    return true
end

-- Снять задания глав, вернуть Знание истории. Возвращает число снятых пройденных глав.
local function ResetChapters(player)
    local Ch = Chronicles.Chapters
    local maps, done, minus = {}, 0, 0
    for _, def in pairs(Ch and Ch.defs or {}) do
        maps[def.map] = true
        local q = def.quest
        if q then
            if player:GetQuestRewardStatus(q) then
                done = done + 1
                minus = minus + ((def.reward and def.reward.knowledge) or 0)
            end
            player:RemoveQuest(q)
        end
    end
    local g = player:GetGUIDLow()
    CharDBExecute("UPDATE chronicle_character SET knowledge = GREATEST(0, knowledge - " .. minus .. ") WHERE guid = " .. g)
    CharDBExecute("DELETE FROM chronicle_progress WHERE guid = " .. g)
    CharDBExecute("DELETE FROM chronicle_journal WHERE guid = " .. g)
    CharDBExecute("DELETE FROM chronicle_distortion_result WHERE guid = " .. g)

    local inChapter = maps[player:GetMapId()]
    if inChapter then StopRunOf(player) end
    -- отвязать инстансы глав, чтобы вход открыл новую копию
    player:RegisterEvent(function(_, _, _, p)
        if not p then return end
        for m in pairs(maps) do
            if p:GetMapId() ~= m then p:UnbindInstance(m, 0); p:UnbindInstance(m, 1) end
        end
    end, C.INSTANCE_DELAY, 1)
    return done, inChapter
end

local function DoReset(gm, target, mode)
    local g = target:GetGUIDLow()
    if target:IsDead() then target:ResurrectPlayer(100) end
    local done, inChapter = ResetChapters(target)

    if mode == "all" then
        for _, q in ipairs(C.HUB_QUESTS) do target:RemoveQuest(q) end
        CharDBExecute("UPDATE chronicle_character SET knowledge = 0 WHERE guid = " .. g)
        target:SetLevel(C.LEVEL_START)
        if Chronicles.RestartPrologue then
            Chronicles.RestartPrologue(target)
        else
            CharDBExecute("UPDATE chronicle_character SET prologue_done = 0 WHERE guid = " .. g)
        end
        Msg(gm, target:GetName() .. ": прогресс сброшен полностью (пройдено глав было: " .. done .. "). Пролог запущен.")
    else
        CharDBExecute("UPDATE chronicle_character SET knowledge = GREATEST(knowledge, " .. C.KNOWLEDGE_PROLOGUE ..
            ") WHERE guid = " .. g .. " AND prologue_done = 1")
        if target:GetLevel() > C.LEVEL_AFTER_PROLOGUE then target:SetLevel(C.LEVEL_AFTER_PROLOGUE) end
        if inChapter and Chronicles.HubPoint then
            local h = Chronicles.HubPoint()
            target:Teleport(h.map, h.x, h.y, h.z, h.o)
        end
        Msg(gm, target:GetName() .. ": главы сброшены (было пройдено: " .. done .. "). Портал А'дала снова ведёт в главу 1.")
    end
    if gm:GetGUIDLow() ~= g then target:SendBroadcastMessage("|cff88ff88[GM]|r Твой прогресс сброшен.") end
end

local function OnCommand(_, player, command)
    if not player or not command then return end
    command = command:lower():gsub("^%s*%.?", ""):gsub("%s+$", "")
    local word, mode = command:match("^(%S+)%s*(%S*)")
    if word ~= "progress" then return end
    if player:GetGMRank() < 1 then return end
    if mode ~= "chapters" and mode ~= "all" then
        Msg(player, ".progress chapters — пройти главы заново;  .progress all — всё с нуля, с пролога. Действует на выбранного игрока или на тебя.")
        return false
    end
    local sel = player:GetSelection()
    local target = (sel and sel:ToPlayer()) or player
    DoReset(player, target, mode)
    return false
end

RegisterPlayerEvent(EV_COMMAND, OnCommand)

print("[Chronicles] system/progress_reset.lua loaded")
