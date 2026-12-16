--[[
  Хроники Азерота — серверное API «Системы».
  Игрокам аддоны не нужны: всё показывается средствами сервера.

  Chronicles.System(player, text, style)   строка Системы в чате
      style: "normal" | "glitch" | "reward"
  Chronicles.Screen(player, text)          крупный текст по центру экрана
]]
Chronicles = Chronicles or {}

local CHAT = {
    normal = "|cff33ccff[Система]|r ",
    glitch = "|cffbf4dff[Сист?ма]|r |cffbf4dff",
    reward = "|cffffd133[Система]|r |cffffd133",
}

function Chronicles.System(player, text, style)
    local prefix = CHAT[style or "normal"] or CHAT.normal
    player:SendBroadcastMessage(prefix .. text .. "|r")
    if style == "reward" or style == "glitch" then
        player:SendAreaTriggerMessage(text) -- важные сообщения дублируются по центру экрана
    end
end

function Chronicles.Screen(player, text)
    player:SendAreaTriggerMessage(text)
end

print("[Chronicles] system.lua loaded")

------------------------------------------------------------------------
-- Диагностика: .chron — какой код загружен на сервере (для GM)
------------------------------------------------------------------------
local SRC = debug.getinfo(1, "S").source:gsub("^@", "")
local ROOT = (SRC:match("^(.*)/[^/]+/[^/]+$") or ".") -- папка lua/server (через ссылку chronicles)

local function ReadFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local t = f:read("*a")
    f:close()
    return t
end

local function GitHead()
    local git = ROOT .. "/../../.git"
    local head = ReadFile(git .. "/HEAD")
    if not head then return "не найден (" .. git .. ")" end
    head = head:gsub("%s+$", "")
    local ref = head:match("^ref: (.+)$")
    if not ref then return head:sub(1, 7) .. " (без ветки)" end
    local sha = ReadFile(git .. "/" .. ref)
    if not sha then
        local packed = ReadFile(git .. "/packed-refs") or ""
        sha = packed:match("(%x+) " .. ref:gsub("%-", "%%-"))
    end
    return (sha and sha:sub(1, 7) or "?") .. " (" .. ref:gsub("^refs/heads/", "") .. ")"
end

RegisterPlayerEvent(42, function(_, player, command)
    if not player or not command then return end
    local word = command:gsub("^%s*%.?", ""):match("^(%S+)")
    if not word or word:lower() ~= "chron" then return end
    if player:GetGMRank() < 1 then return end
    local function say(t) player:SendBroadcastMessage("|cff88ff88[Хроники]|r " .. t) end
    local Ch = Chronicles.Chapters
    say("Коммит на сервере: " .. GitHead() .. ". Папка: " .. ROOT)
    say("Движок глав: " .. (Ch and (Ch.CFG and Ch.CFG.ALLY_ASSIST and "загружен, свежий" or "загружен, СТАРЫЙ — нужен git pull") or "НЕ ЗАГРУЖЕН — смотри ошибки в консоли после reload ale"))
    local defs = {}
    for id in pairs(Ch and Ch.defs or {}) do defs[#defs + 1] = id end
    table.sort(defs)
    say("Главы: " .. (#defs > 0 and table.concat(defs, ", ") or "нет") .. ". Из .story: " .. (Chronicles.Story and "да" or "нет") ..
        ". Сцены: " .. (Chronicles.Scenes and "да" or "нет"))
    local run = Ch and Ch.RunOf and Ch.RunOf(player)
    say("Здесь глава: " .. (run and (run.def.id .. ", этап " .. tostring(run.stage)) or "не идёт"))
    return false
end)
