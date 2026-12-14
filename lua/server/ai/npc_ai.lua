--[[
  Хроники Азерота — «живые» NPC на нейросети: ChatGPT (OpenAI API) или Claude (Anthropic API).

  Игрок пишет в /с рядом с «живым» NPC — NPC отвечает в своей роли (lua/server/ai/personas.lua).
  NPC помнит последние реплики разговора с каждым игроком.

  Ключ API НЕ хранится в репозитории. Положи его в файл lua/server/ai/key.txt (он в .gitignore).
  ChatGPT:
      provider=openai
      key=sk-...
      # model=gpt-6-luna   (по умолчанию; можно gpt-6.1-terra и др.)
  Claude:
      provider=anthropic
      key=sk-ant-...
      # model=claude-haiku-5-5
      # workspace=wrkspc_...
      # auth=bearer        (ключ в заголовке Authorization вместо x-api-key)
  Вместо файла можно задать переменную окружения OPENAI_API_KEY или ANTHROPIC_API_KEY.

  GM-команды:
      .ai on <роль>      выделенный NPC становится «живым» (роли: .ai list)
      .ai off            выключить у выделенного NPC
      .ai list           роли и «живые» NPC
      .ai ask <текст>    спросить выделенного «живого» NPC (без /с)
      .ai status         ключ, модель, состояние
]]
Chronicles = Chronicles or {}
local Ai = {}
Chronicles.Ai = Ai

local PROVIDERS = {
    openai = {
        URL = "https://api.openai.com/v1/chat/completions",
        MODEL = "gpt-6-luna",          -- самая экономичная модель OpenAI на конец 2026
        MAX_TOKENS = 400,              -- с запасом: «рассуждающие» модели тратят часть на размышления
    },
    anthropic = {
        URL = "https://api.anthropic.com/v1/messages",
        MODEL = "claude-haiku-5-5",
        MAX_TOKENS = 160,
    },
}

local CFG = {
    PROVIDER   = "openai",         -- по умолчанию ChatGPT; provider=anthropic в key.txt — Claude
    URL        = PROVIDERS.openai.URL,
    VERSION    = "2026-10-21",     -- заголовок anthropic-version (только для Claude)
    MODEL      = PROVIDERS.openai.MODEL,
    MAX_TOKENS = PROVIDERS.openai.MAX_TOKENS,
    RANGE      = 15,               -- ярдов: кого из «живых» NPC слышит игрок
    COOLDOWN   = 4,                -- секунд между вопросами одного игрока
    PENDING_TTL = 15,              -- секунд: если ответа нет, разрешить новый вопрос
    HISTORY    = 10,               -- сколько последних реплик помнить (вопросы + ответы)
    CHUNK      = 230,              -- байт в одной строке чата (лимит клиента ~255)
    SPEECH     = "player",         -- "player" — белым, как /с; "npc" — обычная речь NPC
}
Ai.CFG = CFG

local EV_CHAT, EV_COMMAND = 18, 42
local CHAT_MSG_SAY = 1

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local DIR = src:match("^(.*)/[^/]+$") or "lua_scripts/chronicles/ai"

local key, workspace, systemInline, authBearer = nil, nil, false, false
local npcs = {}       -- [creature guidLow] = { guid = GUID, persona = id }
local convs = {}      -- ["npcLow:playerLow"] = { {role, content}, ... }
local lastAsk = {}    -- [playerLow] = os.time()
local pending = {}    -- [convKey] = os.time()

------------------------------------------------------------------------
-- Ключ и настройки
------------------------------------------------------------------------
local function SetProvider(name)
    local pr = PROVIDERS[name]
    if not pr then return end
    CFG.PROVIDER, CFG.URL, CFG.MODEL, CFG.MAX_TOKENS = name, pr.URL, pr.MODEL, pr.MAX_TOKENS
end

local function LoadConfig()
    key, workspace = nil, nil
    local model
    local f = io.open(DIR .. "/key.txt", "r")
    if f then
        for line in f:lines() do
            local k, v = line:match("^%s*([%w_]+)%s*=%s*(%S+)%s*$")
            if k == "provider" then SetProvider(v)
            elseif k == "key" then key = v
            elseif k == "model" then model = v
            elseif k == "workspace" then workspace = v
            elseif k == "version" then CFG.VERSION = v
            elseif k == "auth" then authBearer = (v == "bearer") end
        end
        f:close()
    end
    if not key or key == "" then
        key = os.getenv(CFG.PROVIDER == "openai" and "OPENAI_API_KEY" or "ANTHROPIC_API_KEY")
    end
    if model then CFG.MODEL = model end
    return key ~= nil and key ~= ""
end

local function Persona(id)
    local P = Chronicles.AiPersonas or {}
    return P[id]
end

local function Notify(player, text)
    if player then player:SendBroadcastMessage("|cffff9933[ИИ]|r " .. text) end
end

------------------------------------------------------------------------
-- Речь NPC: длинный ответ режется на строки по CHUNK байт (по словам, не разрывая UTF-8)
------------------------------------------------------------------------
local function Chunks(text)
    local out, line = {}, ""
    for word in text:gmatch("%S+") do
        if #line + #word + 1 > CFG.CHUNK and line ~= "" then
            table.insert(out, line); line = word
        else
            line = (line == "") and word or (line .. " " .. word)
        end
    end
    if line ~= "" then table.insert(out, line) end
    return out
end

local function Speak(c, name, text)
    local Scenes = Chronicles.Scenes
    local lines = Chunks(text)
    for i, line in ipairs(lines) do
        local function say(cr)
            if CFG.SPEECH == "player" and Scenes and Scenes.SayAsPlayer then
                Scenes.SayAsPlayer(cr, line, name)
            else
                cr:SendUnitSay(line, 0)
            end
        end
        if i == 1 then say(c) else c:RegisterEvent(function(_, _, _, cr) if cr then say(cr) end end, (i - 1) * 2500, 1) end
    end
    c:PerformEmote(1) -- EMOTE_ONESHOT_TALK
end

------------------------------------------------------------------------
-- Запрос к API
------------------------------------------------------------------------
local function BuildBody(persona, history)
    local system = (Chronicles.AiPersonas.WORLD or "") .. "\n" .. persona.prompt
    local messages = {}
    if CFG.PROVIDER == "openai" then
        messages[1] = { role = "system", content = system }
        for _, m in ipairs(history) do table.insert(messages, { role = m.role, content = m.content }) end
        return Chronicles.Json.encode({ model = CFG.MODEL, max_completion_tokens = CFG.MAX_TOKENS, messages = messages })
    end
    for i, m in ipairs(history) do messages[i] = { role = m.role, content = m.content } end
    local body = { model = CFG.MODEL, max_tokens = CFG.MAX_TOKENS, messages = messages }
    if systemInline then
        messages[1] = { role = "user", content = "[Твоя роль]\n" .. system .. "\n\n[Реплика]\n" .. messages[1].content }
    else
        body.system = system
    end
    return Chronicles.Json.encode(body)
end

local function Headers()
    if CFG.PROVIDER == "openai" then return { ["Authorization"] = "Bearer " .. key } end
    -- Claude: по умолчанию ключ в x-api-key (поддерживается всеми ключами); auth=bearer в key.txt — Authorization: Bearer
    local h = { ["anthropic-version"] = CFG.VERSION }
    if authBearer then h["Authorization"] = "Bearer " .. key else h["x-api-key"] = key end
    if workspace then h["anthropic-workspace-id"] = workspace end
    return h
end

local function ExtractText(data)
    local parts = {}
    if CFG.PROVIDER == "openai" then
        local choice = data and data.choices and data.choices[1]
        local content = choice and choice.message and choice.message.content
        if type(content) == "string" then table.insert(parts, content) end
    else
        for _, block in ipairs((data and data.content) or {}) do
            if block.type == "text" and block.text then table.insert(parts, block.text) end
        end
    end
    local text = table.concat(parts, " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

local Request -- объявлена ниже

local function OnResponse(npcLow, playerLow, convKey, retried)
    return function(status, body)
        pending[convKey] = nil
        local player = GetPlayerByGUID(GetPlayerGUID(playerLow))
        if not player then return end
        local entry = npcs[npcLow]
        local c = entry and player:GetMap():GetWorldObject(entry.guid)
        if not c then return end
        c = c:ToCreature()
        local persona = Persona(entry.persona)

        if status ~= 200 then
            local err = tostring(body):sub(1, 300)
            print("[Chronicles] ИИ: ошибка API " .. tostring(status) .. ": " .. err)
            -- Если API не принимает поле system — повторить с ролью внутри первой реплики
            if CFG.PROVIDER == "anthropic" and status == 400 and not retried and not systemInline and err:find("system") then
                systemInline = true
                return Request(player, c, retried and true or "retry")
            end
            if player:GetGMRank() > 0 then Notify(player, "Ошибка API " .. tostring(status) .. " (подробности в консоли worldserver).") end
            return
        end

        local data, jerr = Chronicles.Json.decode(body)
        local text = data and ExtractText(data) or ""
        if text == "" then
            print("[Chronicles] ИИ: пустой или нечитаемый ответ: " .. tostring(jerr) .. " " .. tostring(body):sub(1, 200))
            return
        end
        local conv = convs[convKey]
        if conv then
            table.insert(conv, { role = "assistant", content = text })
            while #conv > CFG.HISTORY do table.remove(conv, 1) end
            while conv[1] and conv[1].role ~= "user" do table.remove(conv, 1) end -- история начинается с вопроса
        end
        Speak(c, persona and persona.name or c:GetName(), text)
    end
end

Request = function(player, c, retry)
    local npcLow, playerLow = c:GetGUIDLow(), player:GetGUIDLow()
    local entry = npcs[npcLow]
    local persona = entry and Persona(entry.persona)
    if not persona then return end
    local convKey = npcLow .. ":" .. playerLow
    pending[convKey] = os.time()
    HttpRequest("POST", CFG.URL, BuildBody(persona, convs[convKey]), "application/json", Headers(),
        OnResponse(npcLow, playerLow, convKey, retry))
end

function Ai.Ask(player, c, text)
    if not key and not LoadConfig() then
        if player:GetGMRank() > 0 then Notify(player, "Нет ключа API: положи его в lua/server/ai/key.txt (provider=openai, key=...) и сделай reload ale.") end
        return false
    end
    local npcLow, playerLow = c:GetGUIDLow(), player:GetGUIDLow()
    local convKey = npcLow .. ":" .. playerLow
    local now = os.time()
    if pending[convKey] and now - pending[convKey] < CFG.PENDING_TTL then return false end
    if lastAsk[playerLow] and now - lastAsk[playerLow] < CFG.COOLDOWN then return false end
    lastAsk[playerLow] = now

    convs[convKey] = convs[convKey] or {}
    local conv = convs[convKey]
    table.insert(conv, { role = "user", content = player:GetName() .. ": " .. text })
    while #conv > CFG.HISTORY do table.remove(conv, 1) end
    while conv[1] and conv[1].role ~= "user" do table.remove(conv, 1) end
    Request(player, c)
    return true
end

------------------------------------------------------------------------
-- «Живые» NPC
------------------------------------------------------------------------
function Ai.Enable(c, personaId)
    if not Persona(personaId) then return false end
    npcs[c:GetGUIDLow()] = { guid = c:GetGUID(), persona = personaId }
    return true
end

function Ai.Disable(c)
    npcs[c:GetGUIDLow()] = nil
end

local function NearestLiving(player)
    local best, bestD
    local map = player:GetMap()
    for low, entry in pairs(npcs) do
        local obj = map:GetWorldObject(entry.guid)
        if obj then
            local d = player:GetDistance(obj)
            if d <= CFG.RANGE and (not bestD or d < bestD) then best, bestD = obj:ToCreature(), d end
        end
    end
    return best
end

local function OnChat(_, player, msg, chatType)
    if chatType ~= CHAT_MSG_SAY or not msg or msg:sub(1, 1) == "." then return end
    if next(npcs) == nil then return end
    local c = NearestLiving(player)
    if c then Ai.Ask(player, c, msg) end
    -- сообщение игрока не трогаем: он говорит как обычно
end

------------------------------------------------------------------------
-- GM-команды .ai
------------------------------------------------------------------------
local function OnCommand(_, player, command)
    if not player or not command then return end
    local words = {}
    for w in command:gsub("^%s*%.?", ""):gmatch("%S+") do table.insert(words, w) end
    if not words[1] or words[1]:lower() ~= "ai" then return end
    if player:GetGMRank() < 1 then return end
    local sub = (words[2] or "status"):lower()
    local t = player:GetSelection()
    local c = t and t:ToCreature()

    if sub == "on" then
        local id = words[3]
        if not c then Notify(player, "Выдели NPC.") return false end
        if not Persona(id or "") then Notify(player, "Нет роли «" .. tostring(id) .. "». Список: .ai list") return false end
        Ai.Enable(c, id)
        Notify(player, c:GetName() .. " теперь «живой» (роль " .. id .. "). Пиши рядом в /с.")
    elseif sub == "off" then
        if not c then Notify(player, "Выдели NPC.") return false end
        Ai.Disable(c)
        Notify(player, "Выключено у " .. c:GetName() .. ".")
    elseif sub == "list" then
        local ids = {}
        for id, p in pairs(Chronicles.AiPersonas or {}) do if type(p) == "table" then table.insert(ids, id .. " (" .. p.name .. ")") end end
        table.sort(ids)
        Notify(player, "Роли: " .. table.concat(ids, ", "))
        local n = 0
        for _ in pairs(npcs) do n = n + 1 end
        Notify(player, "«Живых» NPC сейчас: " .. n)
    elseif sub == "ask" then
        if not c or not npcs[c:GetGUIDLow()] then Notify(player, "Выдели «живого» NPC (.ai on <роль>).") return false end
        local text = table.concat(words, " ", 3)
        if text == "" then Notify(player, "Пример: .ai ask Кто ты?") return false end
        if not Ai.Ask(player, c, text) then Notify(player, "Подожди немного: NPC ещё думает или ключ не задан.") end
    else -- status
        local ok = LoadConfig()
        Notify(player, "Провайдер: " .. CFG.PROVIDER .. ", ключ: " .. (ok and "загружен" or "НЕТ (lua/server/ai/key.txt)") ..
            ", модель " .. CFG.MODEL)
    end
    return false
end

LoadConfig()
RegisterPlayerEvent(EV_CHAT, OnChat)
RegisterPlayerEvent(EV_COMMAND, OnCommand)
print("[Chronicles] npc_ai.lua loaded: " .. CFG.PROVIDER .. ", ключ " .. (key and "загружен" or "не найден") .. ", модель " .. CFG.MODEL)
